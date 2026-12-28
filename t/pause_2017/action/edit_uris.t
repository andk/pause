use Mojo::Base -strict;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Test::PAUSE::Web;
use utf8;

my $default_for_add_uri = {
    pause99_add_uri_httpupload => ["$Test::PAUSE::Web::AppRoot/t/staging/Hash-RenameKey-0.02.tar.gz", "Hash-RenameKey-0.02.tar.gz"],
    SUBMIT_pause99_add_uri_httpupload => 1,
};

my $default = {
    pause99_edit_uris_3 => "T/TE/TESTUSER/Hash-RenameKey-0.02.tar.gz",
    pause99_edit_uris_2 => 1,
};

Test::PAUSE::Web->setup;

subtest 'get' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->get_ok("$path?ACTION=edit_uris");
        # note $t->content;
    }
};

subtest 'post: basic' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);

        $t->mod_dbh->do("TRUNCATE uris");

        # prepare distribution
        $t->post_ok("$path?ACTION=add_uri", $default_for_add_uri, "Content-Type" => "form-data");

        my %form = %$default;
        $form{pause99_edit_uris_3} =~ s/TESTUSER/$user/;
        $t->post_ok("$path?ACTION=edit_uris", \%form);
        # note $t->content;
    }
};

subtest 'post: update rejects disallowed URIs' => sub {
    my @bad_uris = (
        '//etc/hostname',
        '///etc/hostname',
        '/etc/hostname',
        '../../../etc/hostname',
        'file:///etc/hosts',
        '///etc/hostname?v=1',
        '///etc/hostname#v=1',
        '..',
        'http:///etc/hosts',
    );

    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);

        $t->mod_dbh->do("TRUNCATE uris");
        $t->post_ok("$path?ACTION=add_uri", $default_for_add_uri, "Content-Type" => "form-data");

        my $uriid = $default->{pause99_edit_uris_3};
        $uriid =~ s/TESTUSER/$user/;

        for my $bad (@bad_uris) {
            my %form = (
                pause99_edit_uris_3   => $uriid,
                pause99_edit_uris_4   => 1,
                pause99_edit_uris_uri => $bad,
            );
            $t->post_ok("$path?ACTION=edit_uris", \%form);
            $t->text_like('.error_message' => qr/Invalid URI/, "edit_uris rejected $bad");

            my $rows = $t->mod_db->select('uris', ['uri'], { uriid => $uriid });
            is $rows->[0]{uri} => 'Hash-RenameKey-0.02.tar.gz', "uri unchanged after rejecting $bad";
        }
    }
};

subtest 'post: update accepts valid URIs' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);

        $t->mod_dbh->do("TRUNCATE uris");
        $t->post_ok("$path?ACTION=add_uri", $default_for_add_uri, "Content-Type" => "form-data");

        my $uriid = $default->{pause99_edit_uris_3};
        $uriid =~ s/TESTUSER/$user/;

        for my $good (
            'https://example.invalid/Hash-RenameKey-0.02.tar.gz',
            'Hash-RenameKey-0.03.tar.gz',
        ) {
            my %form = (
                pause99_edit_uris_3   => $uriid,
                pause99_edit_uris_4   => 1,
                pause99_edit_uris_uri => $good,
            );
            $t->post_ok("$path?ACTION=edit_uris", \%form);

            my $rows = $t->mod_db->select('uris', ['uri'], { uriid => $uriid });
            is $rows->[0]{uri} => $good, "edit_uris accepted $good";
        }
    }
};

done_testing;
