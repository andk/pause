use Mojo::Base -strict;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Test::PAUSE::Web;
use File::Path qw/rmtree mkpath/;
use File::Spec;
use Mojo::File qw/path/;
use utf8;

my $http_upload = {
    pause99_add_uri_httpupload => ["$Test::PAUSE::Web::AppRoot/htdocs/index.html", "index.html"],
    SUBMIT_pause99_add_uri_httpupload => 1,
};

Test::PAUSE::Web->setup;

subtest 'get' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        $t->get_ok("$path?ACTION=add_uri");
        # note $t->content;
    }
};

subtest 'get: user with subdirs' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $user_home = $PAUSE::Config->{MLROOT}."/".PAUSE::user2dir($user);
        my $subdir = path("$user_home/test");
        $subdir->make_path;
        $subdir->child("stuff.txt")->spew("Foo");

        my $t = Test::PAUSE::Web->new(user => $user);
        $t->get_ok("$path?ACTION=add_uri");
        $t->text_is('select[name="pause99_add_uri_subdirscrl"] option[value="."]', "."); # default
        $t->text_is('select[name="pause99_add_uri_subdirscrl"] option[value="test"]', "test");
        # note $t->content;
    }
};

subtest 'post: basic' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
    }
};

subtest 'post: under a new subdir' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_subdirtext} = "new_dir";

        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
        like $rows->[0]{uriid} => qr!/new_dir/!, "uriid contains /new_dir/";
    }
};

subtest 'post: under a Perl6 subdir' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_subdirscrl} = "Perl6";

        my $user_home = $PAUSE::Config->{MLROOT}."/".PAUSE::user2dir($user);
        my $subdir = path("$user_home/Perl6");
        $subdir->make_path;
        $subdir->child("stuff.txt")->spew("Foo");

        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
        like $rows->[0]{uriid} => qr!/Perl6/!, "uriid contains /Perl6/";
        ok $rows->[0]{is_perl6};
    }
};

subtest 'post: empty' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_httpupload} = [undef, 'index.html'];

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 0;
    }
};

subtest 'post: renamed' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_httpupload} = ["$Test::PAUSE::Web::AppRoot/htdocs/index.html", 'html/index.html'];
        my $file = $PAUSE::Config->{INCOMING_LOC}."/index.html";
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        # renamed file exists
        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => "index.html",
        });
        is @$rows => 1;
    }
};

subtest 'post: uri' => sub {
    require HTTP::Response;
    require LWP::UserAgent;
    no warnings 'redefine';
    local *LWP::UserAgent::head = sub {
        my ($ua) = @_;
        ok !$ua->is_protocol_supported('file'), 'Uri.pm UA does not support file: protocol';
        return HTTP::Response->new(404);
    };

    for my $url (
        "https://example.invalid/Foo-Bar-0.01.tar.gz",
        "http://example.invalid/Foo-Bar-0.02.tar.gz",
        "ftp://ftp.example.invalid/pub/Foo-Bar-0.03.tar.gz",
    ) {
        for my $test (Test::PAUSE::Web->tests_for('user')) {
            my ($path, $user) = @$test;
            my $t = Test::PAUSE::Web->new(user => $user);
            my %form = (
                pause99_add_uri_uri => $url,
                SUBMIT_pause99_add_uri_uri => 1,
            );

            $t->mod_dbh->do('TRUNCATE uris');
            $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");

            my $rows = $t->mod_db->select('uris', ['*'], {
                userid => $user,
                uri => $url,
            });
            is @$rows => 1, "accepted valid URL $url";
        }
    }
};

subtest 'post: uri rejects disallowed URIs' => sub {
    require LWP::UserAgent;
    no warnings 'redefine';
    local *LWP::UserAgent::head = sub {
        die "unexpected LWP::UserAgent->head call for disallowed URI";
    };

    my @bad_uris = (
        '//etc/hostname',
        '///etc/hostname',
        '/etc/hostname',
        '../../../etc/hostname',
        'file:///etc/hosts',
        'file://'.File::Spec->rel2abs(__FILE__),
        '///etc/hostname?v=1',
        '///etc/hostname#v=1',
        'plain-file.tar.gz',
        'http:///etc/hosts',
    );

    for my $bad (@bad_uris) {
        for my $test (Test::PAUSE::Web->tests_for('user')) {
            my ($path, $user) = @$test;
            my $t = Test::PAUSE::Web->new(user => $user);
            my %form = (
                pause99_add_uri_uri => $bad,
                SUBMIT_pause99_add_uri_uri => 1,
            );

            $t->mod_dbh->do('TRUNCATE uris');
            $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
            $t->text_like('.error_message' => qr/Invalid URL/, "error shown for $bad");

            my $rows = $t->mod_db->select('uris', ['*'], { userid => $user });
            is @$rows => 0, "no row inserted for $bad";
        }
    }
};

subtest 'post: httpupload rejects invalid filenames' => sub {
    for my $bad_name ('..', '$$$') {
        for my $test (Test::PAUSE::Web->tests_for('user')) {
            my ($path, $user) = @$test;
            my $t = Test::PAUSE::Web->new(user => $user);
            my %form = %$http_upload;
            $form{pause99_add_uri_httpupload} = ["$Test::PAUSE::Web::AppRoot/htdocs/index.html", $bad_name];

            $t->mod_dbh->do('TRUNCATE uris');
            $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
            $t->text_like('.error_message' => qr/Invalid uploaded filename/, "error shown for httpupload $bad_name");

            my $rows = $t->mod_db->select('uris', ['*'], { userid => $user });
            is @$rows => 0, "no row inserted for httpupload $bad_name";
        }
    }
};

subtest 'post: upload field validates safe incoming filename' => sub {
    my @bad_uploads = (
        '//etc/hostname',
        '///etc/hostname',
        '/etc/hostname',
        '../../../etc/hostname',
        'file:///etc/hosts',
        '///etc/hostname?v=1',
        '///etc/hostname#v=1',
        '..',
        '.',
        'https://example.invalid/Foo-1.0.tar.gz',
    );

    for my $bad (@bad_uploads) {
        for my $test (Test::PAUSE::Web->tests_for('user')) {
            my ($path, $user) = @$test;
            my $t = Test::PAUSE::Web->new(user => $user);
            my %form = (
                pause99_add_uri_upload => $bad,
                SUBMIT_pause99_add_uri_upload => 1,
            );

            $t->mod_dbh->do('TRUNCATE uris');
            $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
            $t->text_like('.error_message' => qr/Invalid filename/, "error shown for upload $bad");

            my $rows = $t->mod_db->select('uris', ['*'], { userid => $user });
            is @$rows => 0, "no row inserted for upload $bad";
        }
    }

    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = (
            pause99_add_uri_upload => 'Foo-Bar-0.01.tar.gz',
            SUBMIT_pause99_add_uri_upload => 1,
        );

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => 'Foo-Bar-0.01.tar.gz',
        });
        is @$rows => 1, "accepted safe incoming filename in upload field";
    }
};

subtest 'post: CHECKSUMS' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_httpupload} = ["$Test::PAUSE::Web::AppRoot/htdocs/index.html", "CHECKSUMS"],

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        $t->text_like('.error_message' => qr/Files with the name CHECKSUMS cannot be/);
        # note $t->content;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 0;
    }
};

subtest 'post: allow overwrite' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exists";

        $t->mod_dbh->do('TRUNCATE uris');
        for (0 .. 1) {
            $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
            # note $t->content;

            # uploaded file exists
            ok -f $file, "uploaded file exists";
            unlink $file;
        }

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
    }
};

subtest 'post: duplicate' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        $form{pause99_add_uri_httpupload} = ["$Test::PAUSE::Web::AppRoot/htdocs/index.html", "index.tar.gz"],
        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;

        my $res = $t->post("$path?ACTION=add_uri", \%form, "Content-Type" => "form-data");
        is $res->code => 409;
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
    }
};

subtest 'post: to the site top, as various CPAN uploaders do/did' => sub {
    for my $test (Test::PAUSE::Web->tests_for('user')) {
        my ($path, $user) = @$test;
        my $t = Test::PAUSE::Web->new(user => $user);
        my %form = %$http_upload;
        my $file = $PAUSE::Config->{INCOMING_LOC}."/".$form{pause99_add_uri_httpupload}[1];
        ok !-f $file, "file to upload does not exist";

        $t->mod_dbh->do('TRUNCATE uris');
        $t->post_ok("$path", \%form, "Content-Type" => "form-data");
        # note $t->content;

        ok -f $file, "uploaded file exists";
        unlink $file;

        my $rows = $t->mod_db->select('uris', ['*'], {
            userid => $user,
            uri => $form{pause99_add_uri_httpupload}[1],
        });
        is @$rows => 1;
    }
};

done_testing;
