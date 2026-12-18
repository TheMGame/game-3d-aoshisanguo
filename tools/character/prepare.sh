#!/usr/bin/env bash
# 预处理模型（减面+拆分，不绑骨骼）
#   tools/character/prepare.sh <角色名>...            # 读 configs/<角色名>/prepare.json
#   tools/character/prepare.sh --all                  # 所有有 prepare.json 的角色
#   tools/character/prepare.sh path/to/config.json    # 也可以直接给配置路径
#   可加 --no-preview 跳过检查图
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/_config.sh"
run_for_each prepare "$HERE/prepare_model.py" "$@"
