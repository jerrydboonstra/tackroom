#!/usr/bin/perl
# lock.pl <seconds> [fd]: an exclusive flock on fd <fd> (default 5), which the caller opened on the lock file, waiting
# up to <seconds> for it. Exit 0 with the lock held (on that fd, which the caller keeps), 1 when another holder keeps
# it past the wait, 2 when the fd is not open. The kernel drops the lock when its last holder dies. bash 3.2 on macOS has no flock command. Core only.
use strict;
use warnings;
use Fcntl qw(:flock);
use Time::HiRes ();

my $wait = @ARGV ? $ARGV[0] : 0;
my $fd = @ARGV > 1 ? $ARGV[1] : 5;
open my $lock, '>&=', $fd or exit 2;
my $end = time + $wait;
until ( flock $lock, LOCK_EX | LOCK_NB ) {
    exit 1 if time > $end;
    Time::HiRes::sleep(0.1);
}
exit 0;
