#!/usr/bin/env bash
# Local Markdown links and HTML assets in README.md and docs/: files and GitHub heading anchors must exist.
# Usage: tests/unit/doc-links.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
cat > "$T/check.pl" <<'PERL'
use strict;
use warnings;
use utf8;
use File::Basename qw(dirname);
use File::Spec;
my $failed = 0;
my %anchors;
sub contents {
    my ($path) = @_;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path: $!\n";
    local $/;
    return <$fh>;
}
sub headings {
    my ($path) = @_;
    return $anchors{$path} if exists $anchors{$path};
    my (%ids, %used);
    my $text = contents($path);
    $text =~ s/^\s*```[^\n]*\n.*?^\s*```\s*$//msg;
    while ($text =~ /^\#{1,6}\s+(.+?)\s*\#*$/mg) {
        my $id = lc $1;
        $id =~ s/\[([^\]]+)\]\([^)]*\)/$1/g;
        $id =~ s/<[^>]+>//g;
        $id =~ s/[^\p{L}\p{N}_\-\s]//g;
        $id =~ s/ /-/g;
        my $unique = $id;
        my $suffix = 0;
        $unique = $id . '-' . ++$suffix while $used{$unique};
        $used{$unique} = $ids{$unique} = 1;
    }
    return $anchors{$path} = \%ids;
}
for my $page (@ARGV) {
    my $text = contents($page);
    $text =~ s/^\s*```[^\n]*\n.*?^\s*```\s*$//msg;
    $text =~ s/`[^`\n]+`//g;
    my @links = ($text =~ /\]\(([^\s)]+)(?:\s+"[^"]*")?\)/g,
                 $text =~ /\b(?:href|src|srcset)="([^"]+)"/g);
    for my $link (@links) {
        next if $link =~ m{^(?:[a-z][a-z0-9+.-]*:|//)}i;
        $link =~ s/%([0-9a-f]{2})/chr(hex($1))/egi;
        my ($file, $anchor) = split /#/, $link, 2;
        $file =~ s/\?.*//;
        my $target = length($file) ? File::Spec->catfile(dirname($page), $file) : $page;
        if (!-e $target) {
            print "FAIL $page: missing file $link\n";
            $failed = 1;
        } elsif (defined($anchor) && length($anchor) && !headings($target)->{$anchor}) {
            print "FAIL $page: missing anchor $link\n";
            $failed = 1;
        }
    }
}
exit $failed;
PERL
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
perl "$T/check.pl" "$root/README.md" "$root"/docs/*.md
check "README and docs links resolve locally" "$?" 0
# shellcheck disable=SC2016 # Markdown backticks stay literal
printf '# One\n\n## Two: `words`\n\n## Two: `words`\n' > "$T/target.md"
# shellcheck disable=SC2016 # Markdown backticks stay literal
printf '[same](#here) [cross](target.md#two-words) [duplicate](target.md#two-words-1)\n# Here\n![asset](target.md)\n<a href="target.md#one">x</a>\n```\n[ignored](missing)\n```\n`[ignored](missing)`\n' > "$T/valid.md"
perl "$T/check.pl" "$T/valid.md"
check "cross-page and duplicate anchors, HTML and images pass; code is ignored" "$?" 0
printf '[file](missing.md) [anchor](target.md#missing)\n<img src="missing.png">\n' > "$T/broken.md"
out=$(perl "$T/check.pl" "$T/broken.md"); rc=$?
check "broken links fail" "$rc" 1
check "missing files and anchors are each reported" "$(printf '%s\n' "$out" | grep -c '^FAIL ')" 3
exit $fail
