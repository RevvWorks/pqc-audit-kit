# Installs what the kit needs on macOS: `brew bundle` in this folder.
# bash, curl, perl and python3 (3.9+) ship with macOS and its command line tools.
# Then run tools/doctor.sh to check everything.

brew "openssl"     # 3.5+ (tested with 4.0): offers the hybrid post-quantum groups. macOS's own openssl is LibreSSL and can't.
brew "jq"          # JSON parsing in the Cloudflare scripts (also in /usr/bin on recent macOS)
brew "shellcheck"  # only for tools/tests/run.sh
