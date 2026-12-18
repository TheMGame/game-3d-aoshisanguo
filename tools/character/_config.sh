# 被 prepare.sh / rig_import.sh / build.sh 引用：把「角色名」解析成配置文件路径。
# 用法：resolve_config <种类 prepare|rig|build> <角色名 或 json 路径>
# 角色名对应 configs/<角色名>/<种类>.json；直接给 .json 路径也可以。
CONFIG_DIR="${CONFIG_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/configs}"

list_characters() {
  local kind="$1" d
  for d in "$CONFIG_DIR"/*/; do
    [ -f "$d$kind.json" ] && printf '  %s\n' "$(basename "$d")"
  done
}

resolve_config() {
  local kind="$1" arg="$2"
  if [[ "$arg" == *.json ]]; then
    [ -f "$arg" ] || { echo "配置不存在: $arg" >&2; return 1; }
    printf '%s\n' "$arg"
    return
  fi
  if [[ ! "$arg" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "角色名只能包含字母、数字、下划线和短横线: $arg" >&2
    return 1
  fi
  local p="$CONFIG_DIR/$arg/$kind.json"
  if [ ! -f "$p" ]; then
    echo "没有找到 $p" >&2
    echo "已有 $kind 配置的角色：" >&2
    list_characters "$kind" >&2
    return 1
  fi
  printf '%s\n' "$p"
}

# 依次处理多个角色：run_for_each <种类> <python 脚本> <参数...>
# 参数里以 -- 开头的作为选项传给每个角色，其余的是角色名或配置路径；--all 表示所有有该配置的角色。
run_for_each() {
  local kind="$1" script="$2"; shift 2
  local blender="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
  local opts=() targets=() a d
  for a in "$@"; do
    if [ "$a" = "--all" ]; then
      for d in "$CONFIG_DIR"/*/; do [ -f "$d$kind.json" ] && targets+=("$(basename "$d")"); done
    elif [[ "$a" == --* ]]; then
      opts+=("$a")
    else
      targets+=("$a")
    fi
  done
  if [ ${#targets[@]} -eq 0 ]; then
    echo "用法: $(basename "$0") <角色名|config.json>... [--all] [--no-preview]" >&2
    echo "已有 $kind 配置的角色：" >&2
    list_characters "$kind" >&2
    return 1
  fi
  local t cfg
  for t in "${targets[@]}"; do
    cfg="$(resolve_config "$kind" "$t")" || return 1
    echo "== $t ($cfg)"
    "$blender" -b --factory-startup --python "$script" -- "$cfg" ${opts[@]+"${opts[@]}"}
  done
}
