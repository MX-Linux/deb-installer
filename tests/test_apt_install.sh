#!/bin/sh

set -eu

wrapper=$1
temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT HUP INT TERM

# Substitute a harmless command so accepted inputs can be checked without
# invoking APT. Rejected inputs exit before reaching this command.
#
# Fail closed if the production wrapper no longer spells the apt invocation
# this way: the substitution below would then be a silent no-op, and the
# "test" wrapper would exec the real /usr/bin/apt against the temporary
# .deb files below instead of the harmless stand-in command.
if ! grep -Fq 'exec /usr/bin/apt' "$wrapper"; then
    echo "apt-install wrapper no longer spells the apt invocation as expected; refusing to run the substitution test" >&2
    exit 1
fi

test_wrapper="$temp_dir/apt-install"
sed "s|exec /usr/bin/apt|exec /usr/bin/printf '%s\\\\n'|" "$wrapper" > "$test_wrapper"

if grep -Fq 'exec /usr/bin/apt' "$test_wrapper"; then
    echo "apt substitution did not apply to the copy under test" >&2
    exit 1
fi

chmod +x "$test_wrapper"

valid_package=$(mktemp "$temp_dir/package.XXXXXX.deb")
canonical_package=$(readlink -f -- "$valid_package")
second_package="$temp_dir/another package.deb"
touch "$second_package"
alias_path="$temp_dir/package alias.deb"
ln -s "$valid_package" "$alias_path"

# The printf stand-in emits one line per argument. Check the entire batch so
# duplicate originals, reordered packages or word splitting cannot go unnoticed.
check_arguments()
{
    output=$1
    shift
    expected=$(printf '%s\n' -o Acquire::AllowUnsizedPackages=true reinstall -- "$@")
    if [ "$output" != "$expected" ]; then
        printf 'Unexpected APT arguments:\n%s\nExpected:\n%s\n' "$output" "$expected" >&2
        exit 1
    fi
}

output=$("$test_wrapper" "$valid_package")
check_arguments "$output" "$canonical_package"
output=$("$test_wrapper" "$alias_path" "$second_package")
check_arguments "$output" "$canonical_package" "$(readlink -f -- "$second_package")"

rejects()
{
    if "$test_wrapper" "$@" >/dev/null 2>&1; then
        echo "wrapper accepted invalid arguments: $*" >&2
        exit 1
    fi
}

rejects
rejects relative.deb
rejects "$valid_package" "$temp_dir/missing.deb" "$second_package"

mkdir "$temp_dir/directory.deb"
rejects "$temp_dir/directory.deb"

ln -s /etc/passwd "$temp_dir/link.deb"
rejects "$temp_dir/link.deb"
