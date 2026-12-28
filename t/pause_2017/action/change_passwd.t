use Mojo::Base -strict;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Test::PAUSE::Web;
use Time::Piece;
use utf8;

my $default = {
    pause99_change_passwd_pw1 => "new_pass",
    pause99_change_passwd_pw2 => "new_pass",
    pause99_change_passwd_sub => 1,
};

Test::PAUSE::Web->setup;

subtest 'get' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->get_ok("$path?ACTION=change_passwd");
        # note $t->content;
    }
};

subtest 'get: public without ABRA' => sub {
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->authen_dbh->do('TRUNCATE abrakadabra');
        my $res = $t->get("$path?ACTION=change_passwd");
        is $res->code => 403;
        # note $t->content;
    }
};

subtest 'get: public with ABRA' => sub {
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);

        my $chuser = 'TESTUSER';
        my $chpass = 'testpassword';
        $t->authen_dbh->do('TRUNCATE abrakadabra');
        ok $t->authen_db->insert('abrakadabra', {
            user => $chuser,
            chpasswd => PAUSE::hash_abrakadabra($chpass),
            expires => Time::Piece->new(time + 3600)->strftime('%Y-%m-%d %H:%M:%S'),
        });

        $t->get_ok("$path?ACTION=change_passwd&ABRA=$chuser.$chpass");
        # note $t->content;

        # No links should keep ABRA (71a745d)
        my @links = map {$_->attr('href')} $t->dom->at('a');
        ok !grep {$_ =~ /ABRA=/} @links;
    }
};

subtest 'post: basic' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my %form = %$default;
        my $t = Test::PAUSE::Web->new(user => $user);
        my $res = $t->post("$path?ACTION=change_passwd", \%form);
        ok !$res->is_success && $res->code == 403, "Forbidden";
        like $res->content => qr/Failed CSRF check/;
        # note $t->content;
    }
};

subtest 'post_with_token: basic' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my %form = %$default;
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->post_with_token_ok("$path?ACTION=change_passwd", \%form)
          ->text_like("p.password_stored", qr/New password stored/);
        is $t->deliveries => 1, "one delivery for admin";
        # note $t->content;
    }
};

subtest 'post_with_token: user with CENSORED email' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        $user = "TESTCNSRD" if $user eq "TESTUSER";

        my %form = %$default;
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->post_with_token_ok("$path?ACTION=change_passwd", \%form)
          ->text_like("p.password_stored", qr/New password stored/);
        my @deliveries = $t->deliveries;
        is @deliveries => 1, "one delivery for admin";
        my $email = $deliveries[0]->as_string;
        unlike $email => qr/CENSORED/;
        like $email => qr/testcnsrd\@localhost/;
        note $email;
        # note $t->content;
    }
};

subtest 'post_with_token: public without ABRA' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->authen_dbh->do('TRUNCATE abrakadabra');

        my %form = %$default;
        my $res = $t->post_with_token("$path?ACTION=change_passwd", \%form);
        is $res->code => 403;
        # note $t->content;
    }
};

subtest 'post_with_token: public with ABRA' => sub {
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);

        my $chuser = 'TESTUSER';
        my $chpass = 'testpassword';
        $t->authen_dbh->do('TRUNCATE abrakadabra');
        ok $t->authen_db->insert('abrakadabra', {
            user => $chuser,
            chpasswd => PAUSE::hash_abrakadabra($chpass),
            expires => Time::Piece->new(time + 3600)->strftime('%Y-%m-%d %H:%M:%S'),
        });

        my %form = %$default;
        $t->post_with_token_ok("$path?ACTION=change_passwd&ABRA=$chuser.$chpass", \%form);
        $t->text_like("p.password_stored", qr/New password stored/);
        # note $t->content;

        # No links should keep ABRA (71a745d)
        my @links = map {$_->attr('href')} $t->dom->at('a');
        ok !grep {$_ =~ /ABRA=/} @links;

        # Used ABRA is gone (8234a6a)
        my $res = $t->post_with_token("$path?ACTION=change_passwd&ABRA=$chuser.$chpass", \%form);
        ok !$res->is_success;
        is $res->code => 401;
    }
};

subtest 'post_with_token: public with incorrect ABRA' => sub {
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);

        my $chuser = 'TESTUSER';
        my $chpass = 'testpassword';
        my $chhash = PAUSE::hash_abrakadabra($chpass);
        $t->authen_dbh->do('TRUNCATE abrakadabra');
        ok $t->authen_db->insert('abrakadabra', {
            user => $chuser,
            chpasswd => $chhash,
            expires => Time::Piece->new(time + 3600)->strftime('%Y-%m-%d %H:%M:%S'),
        });

        my %form = %$default;
        my $res = $t->post_with_token("$path?ACTION=change_passwd&ABRA=$chuser.wrong$chpass", \%form);
        is $res->code => 401;

        # Presenting the stored H:... hash itself must be rejected
        my $hash_res = $t->post_with_token("$path?ACTION=change_passwd&ABRA=$chuser.$chhash", \%form);
        is $hash_res->code => 401, "stored hash rejected as ABRA token";

        # Multibyte/wide-character ABRA input must return 401 (not 500)
        my $wide_res = $t->get("$path?ACTION=change_passwd&ABRA=$chuser.%E2%98%83");
        is $wide_res->code => 401, "wide-character ABRA token returns 401, not 500";
        # note $t->content;
    }
};

subtest 'get/post: public with legacy 32-hex ABRA fallback' => sub {
    for my $test (Test::PAUSE::Web->tests_for('public')) {
        my ($path, $user) = @$test;
        next if $user; # public only
        my $t = Test::PAUSE::Web->new(user => $user);

        my $chuser = 'TESTUSER';
        my $legacy = 'a' x 32;
        $t->authen_dbh->do('TRUNCATE abrakadabra');
        ok $t->authen_db->insert('abrakadabra', {
            user => $chuser,
            chpasswd => $legacy,
            expires => Time::Piece->new(time + 3600)->strftime('%Y-%m-%d %H:%M:%S'),
        });

        my $bad_res = $t->get("$path?ACTION=change_passwd&ABRA=$chuser." . ('b' x 32));
        is $bad_res->code => 401, "wrong token rejected against legacy 32-hex row";

        $t->get_ok("$path?ACTION=change_passwd&ABRA=$chuser.$legacy");
    }
};

subtest 'post_with_token: passwords mismatch' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = (
            %$default,
            pause99_change_passwd_pw2 => "wrong_pass",
        );
        $t->post_with_token_ok("$path?ACTION=change_passwd", \%form)
          ->text_is("h2", "Error")
          ->text_like("p.error_message", qr/The two passwords didn't match./);
        ok !$t->deliveries, "no delivery for admin";
        # note $t->content;
    }
};

subtest 'post_with_token: only one password' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = (
            %$default,
            pause99_change_passwd_pw2 => undef,
        );
        $t->post_with_token_ok("$path?ACTION=change_passwd", \%form)
          ->text_is("h2", "Error")
          ->text_like("p.error_message", qr/You need to fill in the same password in both fields./);
        ok !$t->deliveries, "no delivery for admin";
        # note $t->content;
    }
};

subtest 'post_with_token: no password' => sub {
    Test::PAUSE::Web->setup;
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = (
            %$default,
            pause99_change_passwd_pw1 => undef,
            pause99_change_passwd_pw2 => undef,
        );
        $t->post_with_token_ok("$path?ACTION=change_passwd", \%form)
          ->text_is("h2", "Error")
          ->text_like("p.error_message", qr/Please fill in the form with passwords./);
        ok !$t->deliveries, "no delivery for admin";
        # note $t->content;
    }
};

done_testing;
