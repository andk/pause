use strict;
use warnings;

use 5.12.0;
use FindBin;
use lib "$FindBin::Bin/../lib";
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/privatelib";

use File::Path qw(make_path);
use File::Spec;
use File::Temp qw(tempdir);
use HTTP::Response;
use Test::More;

use PAUSE;

subtest 'PAUSE URI and filename validation helpers' => sub {
  for my $good_file (qw(
    Foo-Bar-0.01.tar.gz
    index.html
    README.md
    Dist+1.0_@test.zip
  )) {
    ok PAUSE::is_safe_incoming_filename($good_file), "safe incoming filename: $good_file";
    ok PAUSE::is_valid_upload_uri($good_file), "valid upload uri (local): $good_file";
    ok !PAUSE::is_allowed_remote_uri($good_file), "not a remote uri: $good_file";
  }

  for my $good_url (qw(
    http://example.com/Foo-1.0.tar.gz
    https://example.com/path/to/Foo-1.0.tar.gz
    ftp://ftp.example.com/pub/Foo-1.0.tar.gz
    HTTPS://EXAMPLE.COM/Foo-1.0.tar.gz
  )) {
    ok PAUSE::is_allowed_remote_uri($good_url), "allowed remote uri: $good_url";
    ok PAUSE::is_valid_upload_uri($good_url), "valid upload uri (remote): $good_url";
    ok !PAUSE::is_safe_incoming_filename($good_url), "not a safe incoming filename: $good_url";
  }

  for my $bad (
    '',
    '.',
    '..',
    '/etc/hostname',
    '//etc/hostname',
    '///etc/hostname',
    '////etc/hostname',
    '//localhost/etc/hostname',
    '../../../etc/hostname',
    '..%2f..%2fetc/hostname',
    '///etc/hostname?v=1',
    '///etc/hostname#v=1',
    'file:///etc/hosts',
    'file://localhost/etc/hosts',
    'FILE:///etc/hosts',
    'http:///etc/hosts',
    'https://',
    'ftp://',
    'javascript:alert(1)',
    'subdir/file.tar.gz',
    "foo\nbar",
    "Foo-1.0.tar.gz\n",
    "https://example.com/Foo-1.0.tar.gz\n",
    "Foo\r\nBar",
    "Foo\x00Bar",
    'foo?bar',
    'foo#bar',
  ) {
    (my $label = $bad) =~ s/([\x00-\x1f])/sprintf('\\x%02x', ord($1))/ge;
    ok !PAUSE::is_safe_incoming_filename($bad), "rejected incoming filename: $label";
    ok !PAUSE::is_allowed_remote_uri($bad), "rejected remote uri: $label";
    ok !PAUSE::is_valid_upload_uri($bad), "rejected upload uri: $label";
  }
};

subtest 'PAUSE::resolve_incoming_file enforces INCOMING_LOC boundary' => sub {
  my $root      = tempdir(CLEANUP => 1);
  my $incoming  = File::Spec->catdir($root, 'incoming');
  my $incoming2 = File::Spec->catdir($root, 'incoming2');
  my $sub       = File::Spec->catdir($incoming, 'sub');
  my $outside   = File::Spec->catdir($root, 'secret');
  make_path($incoming, $incoming2, $sub, $outside);

  my $good_path = File::Spec->catfile($incoming, 'legit.txt');
  open my $fh1, '>', $good_path or die $!;
  print {$fh1} "legit content\n";
  close $fh1;

  my $secret_path = File::Spec->catfile($outside, 'secret.txt');
  open my $fh2, '>', $secret_path or die $!;
  print {$fh2} "top secret\n";
  close $fh2;

  my $sibling_secret = File::Spec->catfile($incoming2, 'secret.txt');
  open my $fh3, '>', $sibling_secret or die $!;
  print {$fh3} "sibling secret\n";
  close $fh3;

  my $sub_file = File::Spec->catfile($sub, 'file.txt');
  open my $fh4, '>', $sub_file or die $!;
  print {$fh4} "sub file\n";
  close $fh4;

  my $escape_link = File::Spec->catfile($incoming, 'escape.txt');
  symlink $secret_path, $escape_link or die $!;

  my $sibling_link = File::Spec->catfile($incoming, 'escape2.txt');
  symlink '../incoming2/secret.txt', $sibling_link or die $!;

  my $sub_link = File::Spec->catfile($incoming, 'sublink.txt');
  symlink 'sub/file.txt', $sub_link or die $!;

  my $resolved = PAUSE::resolve_incoming_file('legit.txt', $incoming);
  ok defined $resolved && -f $resolved, 'resolves regular file inside INCOMING_LOC';

  ok !defined PAUSE::resolve_incoming_file('escape.txt', $incoming),
    'rejects symlink escaping INCOMING_LOC';
  ok !defined PAUSE::resolve_incoming_file('escape2.txt', $incoming),
    'rejects symlink escaping into sibling prefix directory (incoming2)';
  ok !defined PAUSE::resolve_incoming_file('sublink.txt', $incoming),
    'rejects symlink pointing into subdirectory inside INCOMING_LOC';
  ok !defined PAUSE::resolve_incoming_file('../secret/secret.txt', $incoming),
    'rejects relative traversal';
  ok !defined PAUSE::resolve_incoming_file($secret_path, $incoming),
    'rejects absolute path';
  ok !defined PAUSE::resolve_incoming_file("/$secret_path", $incoming),
    'rejects 2-slash protocol-relative path';
  ok !defined PAUSE::resolve_incoming_file("//$secret_path", $incoming),
    'rejects 3-slash path';
  ok !defined PAUSE::resolve_incoming_file('nonexistent.txt', $incoming),
    'returns undef for missing file';
};

subtest 'bin/paused getit(), is_valid(), and woe() security checks' => sub {
  my $paused_bin = File::Spec->catfile($FindBin::Bin, '..', 'bin', 'paused');
  my $ok = do $paused_bin;
  ok $ok && !$@, 'loaded bin/paused cleanly without running daemon loop'
    or diag($@ || $!);

  my $root     = tempdir(CLEANUP => 1);
  my $incoming = File::Spec->catdir($root, 'incoming');
  my $mlroot   = File::Spec->catdir($root, 'mlroot') . '/';
  my $tmp      = File::Spec->catdir($root, 'tmp') . '/';
  my $outside  = File::Spec->catdir($root, 'outside');
  make_path($incoming, $mlroot, $tmp, $outside);

  local $PAUSE::Config->{INCOMING_LOC} = $incoming;
  local $PAUSE::Config->{MLROOT}       = $mlroot;
  local $PAUSE::Config->{TMP}          = $tmp;

  my $secret_path = File::Spec->catfile($outside, 'PrivatePAUSE.pm');
  open my $sfh, '>', $secret_path or die $!;
  print {$sfh} "secret db password\n";
  close $sfh;

  my $legit_path = File::Spec->catfile($incoming, 'README.txt');
  open my $lfh, '>', $legit_path or die $!;
  print {$lfh} "hello cpan\n";
  close $lfh;

  my $escape_link = File::Spec->catfile($incoming, 'symlink.txt');
  symlink $secret_path, $escape_link or die $!;

  my @logs;
  no warnings qw(redefine once);
  local *mypause_daemon_inspector::logge = sub {
    my ($self, $msg) = @_;
    push @logs, $msg;
  };
  local *PAUSE::newfile_hook = sub { };

  # is_valid() properly validates $uriid
  my $inspector = bless {}, 'mypause_daemon_inspector';
  ok $inspector->is_valid('T/TE/TESTUSER/README.txt'), 'is_valid accepts valid uriid';
  ok !$inspector->is_valid('T/TE/TESTUSER/bad file.txt'), 'is_valid rejects illegal chars in basename';
  ok !$inspector->is_valid('T/TE/TESTUSER/../evil.txt'), 'is_valid rejects dots in dir';

  # Legitimate incoming file succeeds
  {
    @logs = ();
    my $self = bless {
      URIRECORD => {
        uri            => 'README.txt',
        uriid          => 'T/TE/TESTUSER/README.txt',
        nosuccesscount => 0,
        is_perl6       => 0,
      },
    }, 'mypause_daemon_inspector';

    my $res = $self->getit();
    ok $res, 'getit succeeds for legitimate file in INCOMING_LOC';
    ok -f "${mlroot}T/TE/TESTUSER/README.txt", 'legitimate file published to MLROOT';
    ok((grep { /Copying local incoming file/ } @logs), 'logged local incoming copy');
  }

  # Remote URL branch succeeds and enforces protocols_allowed (no file:)
  {
    @logs = ();
    local $mypause_daemon_inspector::UA = undef;
    my @requested_urls;
    local *LWP::UserAgent::request = sub {
      my ($ua, $req, $dest) = @_;
      ok !$ua->is_protocol_supported('file'), 'paused UA does not support file: protocol';
      for my $proto (qw(http https ftp)) {
        ok $ua->is_protocol_supported($proto), "paused UA supports $proto protocol";
      }
      push @requested_urls, $req->uri->as_string;
      open my $fh, '>', $dest or die $!;
      print {$fh} "remote content\n";
      close $fh;
      return HTTP::Response->new(200, 'OK');
    };

    my $self = bless {
      URIRECORD => {
        uri            => 'https://example.invalid/Remote-README.txt',
        uriid          => 'T/TE/TESTUSER/Remote-README.txt',
        nosuccesscount => 0,
        is_perl6       => 0,
      },
    }, 'mypause_daemon_inspector';

    my $res = $self->getit();
    ok $res, 'getit succeeds for valid remote https URL';
    is_deeply \@requested_urls, ['https://example.invalid/Remote-README.txt'],
      'requested exact remote URL';
    ok -f "${mlroot}T/TE/TESTUSER/Remote-README.txt", 'remote file published to MLROOT';
  }

  # Malicious URIs and symlink escape are rejected
  # Note: $secret_path already begins with '/', so "/$secret_path" is 2-slash and "//$secret_path" is 3-slash.
  my @attack_uris = (
    $secret_path,
    "/$secret_path",
    "//$secret_path",
    "//$secret_path?v=1",
    "//$secret_path#v=1",
    "file://$secret_path",
    "file://localhost$secret_path",
    "../outside/PrivatePAUSE.pm",
    "../../../etc/hostname",
    "symlink.txt",
  );

  my $idx = 0;
  for my $attack (@attack_uris) {
    $idx++;
    @logs = ();
    my $uriid = "T/TE/TESTUSER/exfil-$idx.txt";
    my $self = bless {
      URIRECORD => {
        uri            => $attack,
        uriid          => $uriid,
        nosuccesscount => 0,
        is_perl6       => 0,
      },
    }, 'mypause_daemon_inspector';

    my $res = $self->getit();
    ok !$res, "getit rejected malicious uri: $attack";
    ok !-e "${mlroot}${uriid}", "no file published to MLROOT: $attack";
    ok((grep { /^Alert: (?:Disallowed URI|Incoming file not found)/ } @logs),
      "logged rejection alert: $attack");
  }

  # woe() actually invoked at MAXRETRIES: must NOT rename traversal/symlink targets,
  # but MUST rename legitimate files in INCOMING_LOC to ~1~
  {
    my $fake_dbh = bless {}, 'TestFakeDBH';
    my $fake_sth = bless {}, 'TestFakeSTH';
    my $fake_pma = bless {}, 'TestFakePMA';
    my @sent_mails;

    local *TestFakeDBH::quote = sub { my ($s, $v) = @_; "'$v'" };
    local *TestFakeDBH::do    = sub { 1 };
    local *TestFakeSTH::execute       = sub { 1 };
    local *TestFakeSTH::fetchrow_array = sub { ('Test User', 'Test User') };
    local *TestFakePMA::address       = sub { 'testuser@example.invalid' };
    local *PAUSE::MailAddress::new_from_userid = sub { $fake_pma };
    local *mypause_send_mail::send = sub {
      my ($cls, $hdr, $body) = @_;
      push @sent_mails, { header => $hdr, body => $body };
    };

    # 1. Traversal URI must not rename outside file
    {
      my $self = bless {
        NOW  => time,
        DBH  => $fake_dbh,
        STH2 => $fake_sth,
        URIRECORD => {
          uri            => '../outside/PrivatePAUSE.pm',
          uriid          => 'T/TE/TESTUSER/PrivatePAUSE.pm',
          nosuccesscount => $PAUSE::Config->{MAXRETRIES} - 1,
        },
      }, 'mypause_daemon_inspector';

      $self->woe();
      ok -f $secret_path, 'woe() did not rename outside file on traversal URI';
      ok !-e "$secret_path~1~", 'no ~1~ backup created for outside file on traversal URI';
    }

    # 2. Symlink escape must not rename outside target or symlink
    {
      my $self = bless {
        NOW  => time,
        DBH  => $fake_dbh,
        STH2 => $fake_sth,
        URIRECORD => {
          uri            => 'symlink.txt',
          uriid          => 'T/TE/TESTUSER/symlink.txt',
          nosuccesscount => $PAUSE::Config->{MAXRETRIES} - 1,
        },
      }, 'mypause_daemon_inspector';

      $self->woe();
      ok -f $secret_path, 'woe() did not rename outside target of escaping symlink';
      ok !-e "$secret_path~1~", 'no ~1~ backup created for symlink target';
      ok -l $escape_link, 'escaping symlink itself was not renamed';
      ok !-e "$escape_link~1~", 'no ~1~ backup created for escaping symlink';
    }

    # 3. Legitimate file in INCOMING_LOC IS renamed to ~1~
    {
      my $legit_woe = File::Spec->catfile($incoming, 'failed-upload.txt');
      open my $wfh, '>', $legit_woe or die $!;
      print {$wfh} "failed upload\n";
      close $wfh;

      my $self = bless {
        NOW  => time,
        DBH  => $fake_dbh,
        STH2 => $fake_sth,
        URIRECORD => {
          uri            => 'failed-upload.txt',
          uriid          => 'T/TE/TESTUSER/failed-upload.txt',
          nosuccesscount => $PAUSE::Config->{MAXRETRIES} - 1,
        },
      }, 'mypause_daemon_inspector';

      $self->woe();
      ok !-e $legit_woe, 'woe() renamed legitimate incoming file';
      ok -f "$legit_woe~1~", 'woe() created ~1~ backup for legitimate incoming file';
    }
  }
};

subtest 'bin/paused is_valid() pumpking check' => sub {
  require DBI;
  my $root   = tempdir(CLEANUP => 1);
  my $dbfile = File::Spec->catfile($root, 'authen_pause.sqlite');

  my $schema_file = File::Spec->catfile($FindBin::Bin, '..', 'doc', 'schemas', 'authen_pause.schema.sqlite');
  open my $sfh, '<', $schema_file or die "Cannot open $schema_file: $!";
  local $/;
  my $schema_sql = <$sfh>;
  close $sfh;

  my $dbh = DBI->connect("dbi:SQLite:dbname=$dbfile", '', '', { RaiseError => 1 });
  for my $stmt (split /;\s*\n/, $schema_sql) {
    $stmt =~ s/--[^\n]*\n//g;
    $stmt =~ s/^\s+|\s+$//g;
    next unless length $stmt;
    next if $stmt =~ /^(?:BEGIN TRANSACTION|COMMIT)\b/i;
    $dbh->do($stmt);
  }
  $dbh->do("INSERT INTO grouptable (user, ugroup) VALUES (?, ?)", undef, 'PUMPKING', 'pumpking');
  $dbh->disconnect;

  my @logs;
  no warnings qw(redefine once);
  local *mypause_daemon_inspector::logge = sub {
    my ($self, $msg) = @_;
    push @logs, $msg;
  };

  my $inspector = bless {}, 'mypause_daemon_inspector';

  {
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_NAME} = "dbi:SQLite:dbname=$dbfile";
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_USER} = '';
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_PW}   = '';

    @logs = ();
    is $inspector->is_valid('P/PU/PUMPKING/perl-5.38.0.tar.gz'), 1,
      'pumpking allowed to upload perl-5.38.0.tar.gz';

    @logs = ();
    ok !$inspector->is_valid('T/TE/TESTUSER/perl-5.38.0.tar.gz'),
      'non-pumpking rejected for perl-5.38.0.tar.gz';
    ok((grep { /lacks pumpking bit/ } @logs), 'logged Debug for non-pumpking');

    @logs = ();
    ok !$inspector->is_valid('A/AA/perl-5.38.0.tar.gz'),
      'malformed path without userid rejected for perl-5.38.0.tar.gz';
    ok((grep { /could not determine user/ } @logs), 'logged Debug for malformed path');
  }

  {
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_NAME} = 'dbi:NoSuchDriver:nope';
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_USER} = '';
    local $PAUSE::Config->{AUTHEN_DATA_SOURCE_PW}   = '';

    @logs = ();
    my $res = eval { $inspector->is_valid('P/PU/PUMPKING/perl-5.38.0.tar.gz') };
    is $@, '', 'unreachable authen DB does not crash paused';
    ok !$res, 'unreachable authen DB fails closed';
    ok((grep { /^Alert: Failed to check pumpking status/ } @logs),
      'logged Alert on authen DB failure');
  }
};

done_testing;
