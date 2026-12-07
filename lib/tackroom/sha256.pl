#!/usr/bin/perl
# sha256.pl [length]: the SHA-256 of stdin, read as bytes, in lower-case hex; with a length, only its first <length>
# digits. tackroom's store sessions hash the login token (all 64 digits) and the token file's path (16). Core modules only.
use strict;
use warnings;
use Digest::SHA;

my $length = @ARGV ? $ARGV[0] : 64;
exit 2 if $length !~ /\A[1-9][0-9]*\z/xms || $length > 64;
binmode STDIN;
my $sha = Digest::SHA->new(256);
$sha->addfile(*STDIN);
print substr $sha->hexdigest, 0, $length or exit 1;
exit 0;
