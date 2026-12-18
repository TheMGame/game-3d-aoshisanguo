#!/usr/bin/env bash
# 旧流程：减面 + 自动绑骨骼 + 动作，一步到位
#   tools/character/build.sh <角色名>...            # 读 configs/<角色名>/build.json
#   tools/character/build.sh --all                  # 所有有 build.json 的角色
#   tools/character/build.sh path/to/config.json    # 也可以直接给配置路径
#   可加 --no-preview 跳过检查图
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/_config.sh"
run_for_each build "$HERE/build_character.py" "$@"
