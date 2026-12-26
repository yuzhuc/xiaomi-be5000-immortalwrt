#!/bin/sh
# Build the Xiaomi BE5000 firmware from an immortalwrt source tree.
#   sh build.sh [immortalwrt-source-dir]
# Default source dir: the immortalwrt folder next to this one (../immortalwrt).
# Host: Linux or WSL. Prereqs and disk/RAM needs: see immortalwrt README.
# The 162 patches in patches/ are pabragin's BE5000 series (against OpenWrt
# main 2026-11-20). A conflict means immortalwrt drifted from that base:
# fix the hunk, commit, 'git am --continue'.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "${1:-$HERE/../immortalwrt}" && pwd)

cd "$SRC"
git rev-parse --git-dir >/dev/null 2>&1 || { echo "STOP: $SRC is not a git checkout" >&2; exit 1; }
# git am needs a committer identity; the runner has none.
git config user.name  "${BE5000_GIT_NAME:-yuzhuc}"
git config user.email "${BE5000_GIT_EMAIL:-yuzhuc@users.noreply.github.com}"
# 1. The BE5000 patch series, in order. Patches already committed (after a
#    stopped run) are skipped, so 'sh build.sh' resumes after a conflict.
git checkout -B be5000-immortal

# A fresh clone gives every source file a new mtime, which makes OpenWrt
# invalidate cached stamps. In CI, age them when the restored cache was made
# from the same upstream commit; content hashes still trigger needed rebuilds.
age_source=0
if [ "${BE5000_CI_CACHE:-0}" = 1 ]; then
	base_sha=$(git rev-parse HEAD)
	marker=build_dir/.be5000-base
	if [ -f "$marker" ]; then
		if [ "$(cat "$marker")" = "$base_sha" ]; then
			age_source=1
		fi
	elif [ -d staging_dir/host/stamp ]; then
		base_ts=$(git show -s --format=%ct HEAD)
		cache_ts=$(stat -c %Y staging_dir/host/.prereq-build 2>/dev/null || echo 0)
		if [ "$base_ts" -le "$cache_ts" ]; then
			age_source=1
		fi
	fi
	mkdir -p build_dir
	echo "$base_sha" > "$marker"
fi

if [ -d .git/rebase-apply ]; then
	echo "a 'git am' is in progress: resolve it ('git am --continue' or 'git am --abort'), then re-run" >&2
	exit 1
fi
total=$(ls "$HERE"/patches/*.patch | wc -l)
n=0
for p in "$HERE"/patches/*.patch; do
	n=$((n+1))
	subj=$(grep -m1 '^Subject: ' "$p" | sed 's/^Subject: \[PATCH [0-9]*\/[0-9]*\] //')
	if [ -n "$(git log -F --grep="$subj" --oneline)" ]; then
		echo "[$n/$total] already applied: $(basename "$p")"
		continue
	fi
	echo "[$n/$total] $(basename "$p")"
	git am --quiet "$p" || {
		echo "STOP: patch $n failed. Resolve the hunk ('git status' shows where), 'git am --continue', then re-run 'sh $0'." >&2
		exit 1
	}
done

# 2. Feeds: immortalwrt's own plus the third-party feeds that the VPN
#    packages of config/diffconfig need. A package missing from every feed
#    is skipped (with a warning) by 'make defconfig', so the build still works.
# idempotent: only add the feeds if a previous run has not added them yet
# (feeds script requires word-only feed names, no dashes)
if ! grep -q '^src-git be5000passwall ' feeds.conf.default; then
cat >> feeds.conf.default <<'EOF'
src-git be5000passwall https://github.com/Openwrt-Passwall/openwrt-passwall.git
src-git be5000passwallpackages https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git
src-git be5000passwall2 https://github.com/Openwrt-Passwall/openwrt-passwall2.git
src-git be5000openclash https://github.com/vernesong/OpenClash.git
src-git be5000nikki https://github.com/nikkinikki-org/OpenWrt-nikki.git
src-git be5000podkop https://github.com/itdoginfo/podkop.git
src-git be5000youtubeUnblock https://github.com/Waujito/youtubeUnblock.git
EOF
fi
./scripts/feeds update -a
./scripts/feeds install -a

# Age the freshly cloned source when the restored build stamps match it.
if [ "$age_source" = 1 ]; then
	git ls-files -z | xargs -0 -r touch -h -d @1 --
	for d in feeds package/feeds target/linux/feeds; do
		if [ -e "$d" ]; then
			find "$d" -path '*/.git' -prune -o \
				\( -type f -o -type l \) -exec touch -h -d @1 {} +
		fi
	done
fi

# 3. Build config: pabragin's diffconfig (CI-only lines removed).
cp "$HERE/config/diffconfig" .config
make defconfig -s

# 4. Build. A silent make hides the real error on failure; the verbose
# re-run resumes from .buildstamps, so only the failed target rebuilds.
if ! make -j"$(nproc 2>/dev/null || echo 4)"; then
	echo 'Build failed; re-running with V=s to capture the error'
make -j1 V=s
fi

# 5. Collect the images next to this script.
mkdir -p "$HERE/firmware/immortalwrt"
cp bin/targets/airoha/an7563/openwrt-*-xiaomi_be5000-*.bin "$HERE/firmware/immortalwrt/"
( cd "$HERE/firmware/immortalwrt" && { command -v sha256sum >/dev/null 2>&1 && sha256sum *.bin || shasum -a 256 *.bin; } > SHA256SUMS )
echo
echo "Images: $HERE/firmware/immortalwrt/"
ls "$HERE/firmware/immortalwrt/"
