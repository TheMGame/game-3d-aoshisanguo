#!/usr/bin/env bash
# 建筑预处理（减面 + 缩小贴图），和角色共用 tools/character/prepare_model.py
#   tools/building/prepare.sh <建筑名>...     # 读 tools/building/configs/<建筑名>/prepare.json
#   tools/building/prepare.sh --all
#   可加 --no-preview 跳过检查图
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export CONFIG_DIR="$HERE/configs"
source "$HERE/../character/_config.sh"
run_for_each prepare "$HERE/../character/prepare_model.py" "$@"
