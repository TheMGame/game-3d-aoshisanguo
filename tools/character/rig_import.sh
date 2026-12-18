#!/usr/bin/env bash
# 导入外部绑定好的角色，接动作库并导出给 Godot
#   tools/character/rig_import.sh <角色名>...            # 读 configs/<角色名>/rig.json
#   tools/character/rig_import.sh --all                  # 所有有 rig.json 的角色
#   tools/character/rig_import.sh path/to/config.json    # 也可以直接给配置路径
#   可加 --no-preview 跳过检查图
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/_config.sh"
run_for_each rig "$HERE/rig_import.py" "$@"
