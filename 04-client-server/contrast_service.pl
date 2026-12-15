use strict;
use warnings;
use IO::Socket::INET;
use IO::Handle;

sub luminance {
    my ($hex) = @_;
    die "COLOR_MUST_BE_HEX6\n" unless $hex =~ /\A#?([0-9a-fA-F]{6})\z/;
    my @rgb = map { hex($_) / 255 } ($1 =~ /(..)/g);
    @rgb = map { $_ <= 0.04045 ? $_ / 12.92 : (($_ + 0.055) / 1.055) ** 2.4 } @rgb;
    return 0.2126 * $rgb[0] + 0.7152 * $rgb[1] + 0.0722 * $rgb[2];
}

sub answer {
    my ($request) = @_;
    my $response = eval {
        my @fields = split /\t/, $request, -1;
        die "USE_CONTRAST_TEXT_BACKGROUND_THRESHOLD\n" unless @fields == 4 && $fields[0] eq 'CONTRAST';
        my ($first, $second) = (luminance($fields[1]), luminance($fields[2]));
        die "THRESHOLD_MUST_BE_1_TO_21\n" unless $fields[3] =~ /\A[0-9]+(?:\.[0-9]+)?\z/
            && $fields[3] >= 1 && $fields[3] <= 21;
        my ($light, $dark) = $first >= $second ? ($first, $second) : ($second, $first);
        my $ratio = ($light + 0.05) / ($dark + 0.05);
        my $verdict = $ratio >= $fields[3] ? 'PASS' : 'FAIL';
        sprintf "OK\t%.6f\t%s", $ratio, $verdict;
    };
    if ($@) { my $error = $@; chomp $error; return "ERR\t$error"; }
    return $response;
}

sub read_frame {
    my ($socket) = @_;
    my $line = '';
    local $SIG{ALRM} = sub { die "READ_TIMEOUT\n" };
    alarm 5;
    my $result = eval {
        while (1) {
            my $count = sysread($socket, my $char, 1);
            die "INCOMPLETE_REQUEST\n" unless defined($count) && $count == 1;
            last if $char eq "\n";
            die "REQUEST_TOO_LONG\n" if length($line) >= 8192;
            $line .= $char;
        }
        1;
    };
    my $error = $@;
    alarm 0;
    die $error unless $result;
    $line =~ s/\r\z//;
    return $line;
}

sub serve {
    my ($port) = @_;
    my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port,
        Proto => 'tcp', Listen => 8, ReuseAddr => 1) or die "LISTEN_FAILED: $!\n";
    $| = 1;
    local $SIG{PIPE} = 'IGNORE';
    print "READY 127.0.0.1:$port; stop: Ctrl+C\n";
    while (my $socket = $server->accept()) {
        $socket->autoflush(1);
        eval {
            my $request = read_frame($socket);
            my $response = answer($request);
            print {$socket} "$response\n" or die "WRITE_FAILED\n";
            print "$request -> $response\n";
        };
        warn "Connection: $@" if $@;
        close $socket;
    }
    die "ACCEPT_FAILED: $!\n";
}

sub call_server {
    my ($port, @fields) = @_;
    die "ARGUMENT_CONTAINS_SEPARATOR\n" if grep { /[\t\r\n]/ } @fields;
    my $request = join "\t", 'CONTRAST', @fields;
    die "REQUEST_TOO_LONG\n" if length($request) > 8192;
    my $socket = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $port,
        Proto => 'tcp', Timeout => 5) or die "CONNECT_FAILED: $!\n";
    $socket->autoflush(1);
    print {$socket} "$request\n" or die "WRITE_FAILED\n";
    my $response = read_frame($socket);
    close $socket;
    print "$response\n";
    exit 2 if $response =~ /\AERR\t/;
}

eval {
    if (@ARGV == 1 && $ARGV[0] eq '--help') {
        print "contrast_service.pl server PORT\n";
        print "contrast_service.pl client PORT '#RRGGBB' '#RRGGBB' threshold\n";
    } else {
        die "USE_HELP\n" unless @ARGV == 2 || @ARGV == 5;
        my ($mode, $port, @fields) = @ARGV;
        die "INVALID_PORT\n" unless $port =~ /\A[0-9]{1,5}\z/ && $port >= 1024 && $port <= 65535;
        if ($mode eq 'server' && @ARGV == 2) { serve($port); }
        elsif ($mode eq 'client' && @ARGV == 5) { call_server($port, @fields); }
        else { die "USE_HELP\n"; }
    }
    1;
} or do { print STDERR "Error: $@"; exit 2; };
