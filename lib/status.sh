#
# ThermalCore - status collection (JSON for WebUI) + thermal guard
#
# Copyright (C) 2026-2027 ridhzxlabs
# Licensed under the Apache License, Version 2.0
#

# shellcheck shell=sh

# ---------------------------------------------------------------------------
# cpu_usage_pct - instantaneous CPU usage from /proc/stat deltas (-1 if unknown)
# ---------------------------------------------------------------------------
cpu_usage_pct() {
  _stat_line=""
  [ -f "$THERMALCORE_SYSROOT/proc/stat" ] && IFS= read -r _stat_line < "$THERMALCORE_SYSROOT/proc/stat"
  case "$_stat_line" in
    "cpu "*) ;;
    *) print -r -- '-1'; return 1 ;;
  esac
  _total=0; _idle=0; _i=0
  for _v in $_stat_line; do
    case "$_v" in (cpu) continue ;; esac
    is_uint "$_v" || continue
    _total=$(( _total + _v ))
    if [ "$_i" = "3" ] || [ "$_i" = "4" ]; then
      _idle=$(( _idle + _v ))
    fi
    _i=$(( _i + 1 ))
  done
  _now=0
  [ -f "$THERMALCORE_SYSROOT/proc/uptime" ] && IFS= read -r _now < "$THERMALCORE_SYSROOT/proc/uptime"
  _now="${_now%%.*}"
  is_uint "$_now" || _now=0
  _prev_ts=""; _prev_total=""; _prev_idle=""
  if [ -f "$THERMALCORE_CPU_STAT_CACHE" ]; then
    { IFS= read -r _prev_ts; IFS= read -r _prev_total; IFS= read -r _prev_idle; } < "$THERMALCORE_CPU_STAT_CACHE" 2>/dev/null
  fi
  { print -r -- "$_now"; print -r -- "$_total"; print -r -- "$_idle"; } > "$THERMALCORE_CPU_STAT_CACHE" 2>/dev/null
  if is_uint "$_prev_ts" && is_uint "$_prev_total" && is_uint "$_prev_idle"; then
    _age=$(( _now - _prev_ts ))
    if [ "$_age" -ge 0 ] && [ "$_age" -le 60 ]; then
      _dt=$(( _total - _prev_total )); _di=$(( _idle - _prev_idle ))
      if [ "$_dt" -gt 0 ] && [ "$_dt" -lt 100000000 ]; then
        _pct10=$(( (_dt - _di) * 1000 / _dt ))
        print -r -- "$(( _pct10 / 10 )).$(( _pct10 % 10 ))"
        return 0
      fi
    fi
  fi
  print -r -- '-1'
}

# ---------------------------------------------------------------------------
# temp_plausible RAW_CENTI - 0 when within a sane sensor range
# ---------------------------------------------------------------------------
temp_plausible() {
  temp_tenths_val "$1" || return 1
  [ "$_TT" -gt -500 ] && [ "$_TT" -lt 1100 ]
}

# ---------------------------------------------------------------------------
# _zones_json - emit JSON array of plausible thermal zones
# ---------------------------------------------------------------------------
_zones_json() {
  _z_first=1
  _z_max_t=-9999; _z_max_type=""
  print -nr -- '['
  for _z in "$THERMALCORE_SYSROOT/sys/class/thermal"/thermal_zone*; do
    [ -d "$_z" ] || continue
    _z_idx="${_z##*thermal_zone}"
    case "$_z_idx" in (*[!0-9]*) continue ;; esac
    _z_raw=""
    IFS= read -r _z_raw < "$_z/temp" 2>/dev/null
    is_int "$_z_raw" || continue
    case "$_z_raw" in
      -*) _z_abs="${_z_raw#-}"; _z_neg=1 ;;
      *)  _z_abs="$_z_raw"; _z_neg=0 ;;
    esac
    if [ "$_z_abs" -ge 1000 ]; then
      _z_t=$(( (_z_abs + 50) / 100 ))
    elif [ "$_z_abs" -ge 100 ]; then
      _z_t="$_z_abs"
    else
      _z_t=$(( _z_abs * 10 ))
    fi
    [ "$_z_neg" = 1 ] && _z_t=$(( -_z_t ))
    { [ "$_z_t" -gt -500 ] && [ "$_z_t" -lt 1100 ]; } || continue
    _z_type=""
    IFS= read -r _z_type < "$_z/type" 2>/dev/null
    [ -n "$_z_type" ] || _z_type="zone${_z_idx}"
    if [ "$_z_t" -lt 0 ]; then
      _z_a=$(( -_z_t )); _z_sign="-"
    else
      _z_a="$_z_t"; _z_sign=""
    fi
    _z_ctext="${_z_sign}$(( _z_a / 10 )).$(( _z_a % 10 ))"
    [ "$_z_first" = 1 ] && _z_first=0 || print -nr -- ','
    case "$_z_type" in
      *\\*|*\"*|*"$THERMALCORE_TAB"*)
        _z_type="$(print -nr -- "$_z_type" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')" ;;
    esac
    _z_json="{\"zone\":${_z_idx},\"type\":\"${_z_type}\",\"temp_c\":${_z_ctext}}"
    print -nr -- "$_z_json"
    [ "$_z_t" -gt "$_z_max_t" ] && { _z_max_t="$_z_t"; _z_max_type="$_z_type"; }
  done
  print -nr -- ']'
  if [ "$_z_max_t" = "-9999" ]; then
    print -r -- "-999	n/a" > "$THERMALCORE_DATA/.zones_max.$$" 2>/dev/null
  else
    if [ "$_z_max_t" -lt 0 ]; then
      _z_ma=$(( -_z_max_t )); _z_ms="-"
    else
      _z_ma="$_z_max_t"; _z_ms=""
    fi
    print -r -- "${_z_ms}$(( _z_ma / 10 )).$(( _z_ma % 10 ))	$_z_max_type" > "$THERMALCORE_DATA/.zones_max.$$" 2>/dev/null
  fi
}

# ---------------------------------------------------------------------------
# _clusters_json - CPU cluster array
# ---------------------------------------------------------------------------
_clusters_json() {
  _first=1
  print -nr -- '['
  for _p in "$THERMALCORE_SYSROOT/sys/devices/system/cpu/cpufreq"/policy*; do
    [ -d "$_p" ] || continue
    _base="${_p##*/}"; _pol="${_base#policy}"
    case "$_pol" in (*[!0-9]*) continue ;; esac
    read_val "/sys/devices/system/cpu/cpufreq/$_base/scaling_governor"; _gov="$_RV"
    read_val "/sys/devices/system/cpu/cpufreq/$_base/scaling_cur_freq"; _cur="$_RV"
    read_val "/sys/devices/system/cpu/cpufreq/$_base/scaling_min_freq"; _smin="$_RV"
    read_val "/sys/devices/system/cpu/cpufreq/$_base/scaling_max_freq"; _smax="$_RV"
    read_val "/sys/devices/system/cpu/cpufreq/$_base/cpuinfo_max_freq"; _cpuinfo_max="$_RV"
    read_val "/sys/devices/system/cpu/cpufreq/$_base/related_cpus"; _related="$_RV"
    freq_pct_val "${_cur:-0}" "${_cpuinfo_max:-0}"; _freqpct="$_FPCT"
    _jpol="$_pol"; _jrel="${_related:-}"; _jgov="${_gov:-unknown}"
    case "$_jpol$_jrel$_jgov" in
      *\\*|*\"*|*"$THERMALCORE_TAB"*)
        _jpol="$(json_escape "$_jpol")"; _jrel="$(json_escape "$_jrel")"; _jgov="$(json_escape "$_jgov")" ;;
    esac
    [ "$_first" = 1 ] && _first=0 || print -nr -- ','
    _c_json="{\"policy\":\"$_jpol\",\"related\":\"$_jrel\",\"governor\":\"$_jgov\",\"cur_khz\":${_cur:-0},\"min_khz\":${_smin:-0},\"max_khz\":${_smax:-0},\"cap_khz\":${_cpuinfo_max:-0},\"freq_pct\":${_freqpct:-0}}"
    print -nr -- "$_c_json"
  done
  print -nr -- ']'
}

# ---------------------------------------------------------------------------
# _storage_json - storage array
# ---------------------------------------------------------------------------
_storage_json() {
  _first=1
  print -nr -- '['
  for _s in $(storage_devs); do
    read_val "/sys/block/$_s/queue/scheduler"; _raw="$_RV"
    case "$_raw" in
      *"["*"]"*) _sel="${_raw##*\[}"; _sel="${_sel%%\]*}" ;;
      *" "*) _sel="${_raw%% *}" ;;
      *) _sel="$_raw" ;;
    esac
    read_val "/sys/block/$_s/queue/read_ahead_kb"; _ra="$_RV"
    [ "$_first" = 1 ] && _first=0 || print -nr -- ','
    _s_json="{\"dev\":\"$_s\",\"scheduler\":\"${_sel:-?}\",\"read_ahead_kb\":${_ra:-0}}"
    print -nr -- "$_s_json"
  done
  print -nr -- ']'
}

# ---------------------------------------------------------------------------
# _vm_json
# ---------------------------------------------------------------------------
_vm_json() {
  read_val /proc/sys/vm/swappiness; _swp="$_RV"
  read_val /proc/sys/vm/vfs_cache_pressure; _vcp="$_RV"
  read_val /proc/sys/vm/dirty_ratio; _dr="$_RV"
  read_val /proc/sys/vm/dirty_background_ratio; _dbr="$_RV"
  read_val /proc/sys/vm/compaction_proactiveness; _cp="$_RV"
  print -nr -- "{\"swappiness\":${_swp:-0},\"vfs_cache_pressure\":${_vcp:-0},\"dirty_ratio\":${_dr:-0},\"dirty_background_ratio\":${_dbr:-0},\"compaction_proactiveness\":${_cp:-0}}"
}

# ---------------------------------------------------------------------------
# _gpu_json
# ---------------------------------------------------------------------------
_gpu_json() {
  _gp="$(_gpu_paths 2>/dev/null)" || { print -nr -- '{"name":"","governor":"","cur_hz":0,"min_hz":0,"max_hz":0,"freq_pct":0}'; return 0; }
  _kind="${_gp%%	*}"; _dir="${_gp#*	}"
  if [ "$_kind" = "devfreq" ]; then
    read_val "${_dir}/name"; _name="$_RV"; [ -z "$_name" ] && _name="${_dir##*/}"
    read_val "${_dir}/governor"; _gov="$_RV"
    read_val "${_dir}/cur_freq"; _cur="$_RV"
    [ -z "$_cur" ] && { read_val "${_dir}/target_freq"; _cur="$_RV"; }
    read_val "${_dir}/min_freq"; _min="$_RV"
    read_val "${_dir}/max_freq"; _max="$_RV"
    _absmax=""
    read_val "${_dir}/available_frequencies"; _avail="$_RV"
    for _f in $_avail; do
      is_uint "$_f" || continue
      if [ -z "$_absmax" ] || num_gt "$_f" "$_absmax"; then _absmax="$_f"; fi
    done
    [ -z "$_absmax" ] && _absmax="$_max"
    freq_pct_val "${_cur:-0}" "${_absmax:-0}"; _pct="$_FPCT"
    _g_json="{\"name\":\"${_name}\",\"governor\":\"${_gov:-unknown}\",\"cur_hz\":${_cur:-0},\"min_hz\":${_min:-0},\"max_hz\":${_max:-0},\"freq_pct\":${_pct:-0}}"
    print -nr -- "$_g_json"
  else
    read_val "${_dir}/gpuclk"; _cur="$_RV"
    read_val "${_dir}/min_gpuclk"; _min="$_RV"
    read_val "${_dir}/max_gpuclk"; _max="$_RV"
    _g_json="{\"name\":\"${_dir##*/}\",\"governor\":\"\",\"cur_hz\":${_cur:-0},\"min_hz\":${_min:-0},\"max_hz\":${_max:-0},\"freq_pct\":0}"
    print -nr -- "$_g_json"
  fi
}

# ---------------------------------------------------------------------------
# guard_state_file - path helper
# guard_write_state TRIGGERED BATTERY_C REASON [SKIN_C SOC_C LAST_ACTION NOW]
# ---------------------------------------------------------------------------
guard_write_state() {
  _gws_triggered="$1"; _gws_bat="$2"; _gws_reason="$3"
  _gws_skin="${4:-}"; _gws_soc="${5:-}"
  _gws_last="${6:-0}"; is_uint "$_gws_last" || _gws_last=0
  _gws_now="${7:-}"
  is_uint "$_gws_now" || _gws_now="$(now_ts)"
  init_dirs
  cat > "$THERMALCORE_GUARD_STATE.tmp" <<EOF
triggered=$_gws_triggered
last_check=$_gws_now
battery_c=$_gws_bat
skin_c=$_gws_skin
soc_c=$_gws_soc
last_action=$_gws_last
reason=$_gws_reason
EOF
  mv "$THERMALCORE_GUARD_STATE.tmp" "$THERMALCORE_GUARD_STATE"
  chmod 0644 "$THERMALCORE_GUARD_STATE"
}

guard_triggered() {
  [ "$(config_get triggered "$THERMALCORE_GUARD_STATE" 2>/dev/null)" = "1" ]
}

battery_dir() {
  for _bd in battery bms battery0 mtk-battery qcom-battery main-battery BATTERY; do
    if [ -d "$THERMALCORE_SYSROOT/sys/class/power_supply/$_bd" ]; then
      print -nr -- "$_bd"; return 0
    fi
  done
  print -nr -- battery
}

battery_temp_c() {
  _bdir="$(battery_dir)"
  read_val "/sys/class/power_supply/$_bdir/temp"; _raw="$_RV"
  if [ -n "$_raw" ] && is_int "$_raw"; then
    normalize_temp "$_raw"; return 0
  fi
  # fallback: battery-like thermal zone
  for _z in "$THERMALCORE_SYSROOT/sys/class/thermal"/thermal_zone*; do
    [ -d "$_z" ] || continue
    read_val "${_z#${THERMALCORE_SYSROOT}}/type"; _t="$_RV"
    case "$_t" in
      *battery*|*Battery*|*BATTERY*)
        read_val "${_z#${THERMALCORE_SYSROOT}}/temp"; _raw="$_RV"
        if is_int "$_raw" && temp_plausible "$_raw"; then
          normalize_temp "$_raw"; return 0
        fi ;;
    esac
  done
  print -r -- '0.0'
  return 1
}

# ---------------------------------------------------------------------------
# guard_sample_temps - read all thermal zones once; sets skin/soc tenths:
#   _GT_SKIN_T _GT_SKIN_SRC _GT_SOC_T _GT_SOC_SRC (empty when unavailable)
# skin priority: override > *skin* > ap_ntc > other *ntc* (not charger/PA/modem)
# soc: hottest zone matching *soc* or *tsens*
# ---------------------------------------------------------------------------
guard_sample_temps() {
  _GT_SKIN_T=""; _GT_SOC_T=""; _GT_SKIN_SRC=""; _GT_SOC_SRC=""
  _gsx_skin_rank=99
  _gsx_override="${THERMALCORE_GUARD_SKIN_ZONE:-$(config_get THERMAL_GUARD_SKIN_ZONE 2>/dev/null)}"
  case "$_gsx_override" in ''|auto|AUTO) _gsx_override="" ;; esac
  for _gsx_z in "$THERMALCORE_SYSROOT/sys/class/thermal"/thermal_zone*; do
    [ -d "$_gsx_z" ] || continue
    _gsx_idx="${_gsx_z##*thermal_zone}"
    case "$_gsx_idx" in (*[!0-9]*) continue ;; esac
    read_val "/sys/class/thermal/thermal_zone$_gsx_idx/type"; _gsx_type="$_RV"
    read_val "/sys/class/thermal/thermal_zone$_gsx_idx/temp"; _gsx_raw="$_RV"
    is_int "$_gsx_raw" || continue
    temp_plausible "$_gsx_raw" || continue
    temp_tenths_val "$_gsx_raw" || continue
    _gsx_t="$_TT"
    _gsx_rank=99
    if [ -n "$_gsx_override" ]; then
      case "$_gsx_override" in
        "$_gsx_idx"|"$_gsx_type") _gsx_rank=0 ;;
      esac
    fi
    if [ "$_gsx_rank" != "0" ]; then
      case "$_gsx_type" in
        *[Ss][Kk][Ii][Nn]*) _gsx_rank=1 ;;
        *[Aa][Pp]_[Nn][Tt][Cc]*|*[Aa][Pp]-[Nn][Tt][Cc]*) _gsx_rank=2 ;;
        *)
          case "$_gsx_type" in
            *[Nn][Tt][Cc]*)
              case "$_gsx_type" in
                *[Cc][Hh][Gg]*|*[Cc][Hh][Aa][Rr][Gg]*|*[Pp][Aa]*|*[Ll][Tt][Ee]*|*[Nn][Rr]*) ;;
                *) _gsx_rank=3 ;;
              esac ;;
          esac ;;
      esac
    fi
    if [ "$_gsx_rank" -lt "$_gsx_skin_rank" ]; then
      _gsx_skin_rank="$_gsx_rank"
      _GT_SKIN_T="$_gsx_t"
      _GT_SKIN_SRC="$_gsx_type"
    fi
    case "$_gsx_type" in
      *[Ss][Oo][Cc]*|*[Tt][Ss][Ee][Nn][Ss]*)
        if [ -z "$_GT_SOC_T" ] || [ "$_gsx_t" -gt "$_GT_SOC_T" ]; then
          _GT_SOC_T="$_gsx_t"
          _GT_SOC_SRC="$_gsx_type"
        fi ;;
    esac
  done
  return 0
}

# ---------------------------------------------------------------------------
# guard_effective_interval BASE - triple interval (max 300s) while screen off
# ---------------------------------------------------------------------------
guard_effective_interval() {
  _gei_base="$1"; is_uint "$_gei_base" || _gei_base=30
  [ "$_gei_base" -lt 10 ] && _gei_base=10
  _gei_screen=255
  if command -v relief_screen >/dev/null 2>&1; then
    relief_screen
    _gei_screen="${_SCREEN:-255}"
  fi
  if [ "$_gei_screen" = "0" ]; then
    _gei_eff=$(( _gei_base * 3 ))
    [ "$_gei_eff" -gt 300 ] && _gei_eff=300
  else
    _gei_eff="$_gei_base"
  fi
  print -r -- "$_gei_eff"
}

# ---------------------------------------------------------------------------
# guard_mitigate - emergency cap when overheating (cpufreq only, reversible).
# Lower-only: never raises a cap that is already at/below the target.
# ---------------------------------------------------------------------------
guard_mitigate() {
  _reason="$1"
  log "guard: MITIGATE ($_reason) — capping CPU to 70%, GPU to 60%"
  for _p in "$(spath /sys/devices/system/cpu/cpufreq)"/policy*; do
    [ -d "$_p" ] || continue
    _base="${_p##*/}"
    _cmin="$(read_file "/sys/devices/system/cpu/cpufreq/$_base/cpuinfo_min_freq")"
    _cmax="$(read_file "/sys/devices/system/cpu/cpufreq/$_base/cpuinfo_max_freq")"
    is_uint "$_cmax" || continue
    _target="$(pct_value "$_cmax" 70)"
    _snap="$(pick_freq "/sys/devices/system/cpu/cpufreq/$_base/scaling_available_frequencies" "$_target")"
    is_uint "$_snap" || _snap="$_target"
    _cur_max="$(read_file "/sys/devices/system/cpu/cpufreq/$_base/scaling_max_freq")"
    if is_uint "$_cur_max" && [ "$_snap" -ge "$_cur_max" ]; then
      log "guard: cpu[$_base] already <= cap target (${_cur_max} kHz), keeping"
      continue
    fi
    _cur_min="$(read_file "/sys/devices/system/cpu/cpufreq/$_base/scaling_min_freq")"
    is_uint "$_cur_min" && [ "$_snap" -lt "$_cur_min" ] && write_file "/sys/devices/system/cpu/cpufreq/$_base/scaling_min_freq" "${_cmin:-0}"
    if write_file "/sys/devices/system/cpu/cpufreq/$_base/scaling_max_freq" "$_snap"; then
      applied_record "cpu_${_base}_max" "$_snap"
    fi
  done
  _gp="$(_gpu_paths 2>/dev/null)" && {
    _kind="${_gp%%	*}"; _dir="${_gp#*	}"
    if [ "$_kind" = "devfreq" ]; then
      _absmax="$(cat "$(spath "${_dir}/available_frequencies")" 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | tail -n 1)"
      if [ -n "$_absmax" ]; then
        _target="$(pct_value "$_absmax" 60)"
        _snap="$(pick_freq "${_dir}/available_frequencies" "$_target")"
        is_uint "$_snap" || _snap="$_target"
        _cur_max="$(read_file "${_dir}/max_freq")"
        if is_uint "$_cur_max" && [ "$_snap" -ge "$_cur_max" ]; then
          log "guard: gpu already <= cap target (${_cur_max} Hz), keeping"
        else
          write_file "${_dir}/max_freq" "$_snap"
        fi
      fi
    fi
  }
}

# ---------------------------------------------------------------------------
# guard_tick - one guard evaluation (skin + SoC + battery, hysteresis, rate limit)
# ---------------------------------------------------------------------------
guard_tick() {
  _gt_now="$(now_ts)"
  _gt_triggered="$(config_get triggered "$THERMALCORE_GUARD_STATE" 2>/dev/null)"
  is_uint "$_gt_triggered" || _gt_triggered=0
  _gt_last_action="$(config_get last_action "$THERMALCORE_GUARD_STATE" 2>/dev/null)"
  is_uint "$_gt_last_action" || _gt_last_action=0
  _gt_bat_max="$(config_get THERMAL_GUARD_BATTERY_MAX_C)"; is_uint "$_gt_bat_max" || _gt_bat_max=45
  _gt_bat_rec="$(config_get THERMAL_GUARD_RECOVER_C)"; is_uint "$_gt_bat_rec" || _gt_bat_rec=42
  _gt_skin_max="$(config_get THERMAL_GUARD_SKIN_MAX_C)"; is_uint "$_gt_skin_max" || _gt_skin_max=43
  _gt_skin_rec="$(config_get THERMAL_GUARD_SKIN_RECOVER_C)"; is_uint "$_gt_skin_rec" || _gt_skin_rec=41
  _gt_soc_max="$(config_get THERMAL_GUARD_SOC_MAX_C)"; is_uint "$_gt_soc_max" || _gt_soc_max=80
  _gt_soc_rec="$(config_get THERMAL_GUARD_SOC_RECOVER_C)"; is_uint "$_gt_soc_rec" || _gt_soc_rec=75
  _gt_rate="$(config_get THERMAL_GUARD_RATE_LIMIT_S)"; is_uint "$_gt_rate" || _gt_rate=60
  [ "$_gt_rate" -lt 1 ] && _gt_rate=1

  guard_sample_temps
  _gt_bat="$(battery_temp_c)"
  _gt_bat10=0
  case "$_gt_bat" in
    *.*) _gt_bi="${_gt_bat%%.*}"; _gt_bf="${_gt_bat#*.}"; _gt_bf="${_gt_bf%${_gt_bf#?}}" ;;
    *)   _gt_bi="${_gt_bat:-0}"; _gt_bf=0 ;;
  esac
  case "$_gt_bi" in
    -*) _gt_bneg=1; _gt_bi="${_gt_bi#-}" ;;
    *)  _gt_bneg=0 ;;
  esac
  is_uint "$_gt_bi" || _gt_bi=0
  is_uint "$_gt_bf" || _gt_bf=0
  _gt_bat10=$(( _gt_bi * 10 + _gt_bf ))
  [ "$_gt_bneg" = "1" ] && _gt_bat10=$(( -_gt_bat10 ))

  _gt_skin_txt=""
  if [ -n "$_GT_SKIN_T" ]; then tenths_to_c_val "$_GT_SKIN_T"; _gt_skin_txt="$_TC"; fi
  _gt_soc_txt=""
  if [ -n "$_GT_SOC_T" ]; then tenths_to_c_val "$_GT_SOC_T"; _gt_soc_txt="$_TC"; fi

  _gt_over=0; _gt_calm=1; _gt_reason=""
  if [ "$_gt_bat10" -ge $(( _gt_bat_max * 10 )) ]; then
    _gt_over=1; _gt_reason="${_gt_reason}battery ${_gt_bat}C>=${_gt_bat_max}C; "
  fi
  [ "$_gt_bat10" -gt $(( _gt_bat_rec * 10 )) ] && _gt_calm=0
  if [ -n "$_GT_SKIN_T" ]; then
    if [ "$_GT_SKIN_T" -ge $(( _gt_skin_max * 10 )) ]; then
      _gt_over=1; _gt_reason="${_gt_reason}skin ${_gt_skin_txt}C>=${_gt_skin_max}C; "
    fi
    [ "$_GT_SKIN_T" -gt $(( _gt_skin_rec * 10 )) ] && _gt_calm=0
  fi
  if [ -n "$_GT_SOC_T" ]; then
    if [ "$_GT_SOC_T" -ge $(( _gt_soc_max * 10 )) ]; then
      _gt_over=1; _gt_reason="${_gt_reason}soc ${_gt_soc_txt}C>=${_gt_soc_max}C; "
    fi
    [ "$_GT_SOC_T" -gt $(( _gt_soc_rec * 10 )) ] && _gt_calm=0
  fi
  str_trim "$_gt_reason"; _gt_reason="$_ST"
  _gt_reason="${_gt_reason%; }"

  if [ "$_gt_over" = "1" ]; then
    if [ "$_gt_triggered" != "1" ]; then
      _gt_elapsed=$(( _gt_now - _gt_last_action ))
      if [ "$_gt_last_action" = "0" ] || [ "$_gt_elapsed" -ge "$_gt_rate" ] || [ "$_gt_elapsed" -lt 0 ]; then
        log "guard: TRIGGER ($_gt_reason)"
        guard_mitigate "$_gt_reason"
        guard_write_state 1 "$_gt_bat" "$_gt_reason" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_now" "$_gt_now"
      else
        guard_write_state 0 "$_gt_bat" "rate-limited: $_gt_reason" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_last_action" "$_gt_now"
      fi
    else
      guard_write_state 1 "$_gt_bat" "$_gt_reason" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_last_action" "$_gt_now"
    fi
  elif [ "$_gt_calm" = "1" ]; then
    if [ "$_gt_triggered" = "1" ]; then
      _gt_elapsed=$(( _gt_now - _gt_last_action ))
      if [ "$_gt_elapsed" -ge "$_gt_rate" ] || [ "$_gt_elapsed" -lt 0 ]; then
        log "guard: recovered (skin=${_gt_skin_txt:-n/a}C soc=${_gt_soc_txt:-n/a}C battery=${_gt_bat}C), re-applying '$(current_profile)'"
        apply_profile "$(current_profile)" >/dev/null 2>&1
        guard_write_state 0 "$_gt_bat" "recovered" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_now" "$_gt_now"
      else
        guard_write_state 1 "$_gt_bat" "recover-rate-limited" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_last_action" "$_gt_now"
      fi
    else
      guard_write_state 0 "$_gt_bat" "ok" "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_last_action" "$_gt_now"
    fi
  else
    guard_write_state "$_gt_triggered" "$_gt_bat" "$( [ "$_gt_triggered" = "1" ] && echo holding || echo ok )" \
      "$_gt_skin_txt" "$_gt_soc_txt" "$_gt_last_action" "$_gt_now"
  fi
}

# ---------------------------------------------------------------------------
# guard_loop - persistent watchdog (started by service.sh when enabled)
# ---------------------------------------------------------------------------
guard_loop() {
  init_dirs
  log "guard: started (pid $$)"
  while :; do
    _en="$(config_get ENABLE_THERMAL_GUARD)"
    [ "$_en" = "0" ] && { log "guard: disabled via config, exiting"; rm -f "$THERMALCORE_GUARD_PID"; return 0; }
    _int="$(config_get THERMAL_GUARD_INTERVAL)"; is_uint "$_int" || _int=30
    [ "$_int" -lt 10 ] && _int=10
    guard_tick
    _eff="$(guard_effective_interval "$_int")"
    sleep "$_eff"
  done
}

guard_start() {
  init_dirs
  if [ -f "$THERMALCORE_GUARD_PID" ]; then
    _old="$(cat "$THERMALCORE_GUARD_PID" 2>/dev/null)"
    if is_uint "$_old" && kill -0 "$_old" 2>/dev/null; then
      printf 'guard already running (pid %s)\n' "$_old"; return 1
    fi
  fi
  guard_loop >/dev/null 2>&1 &
  _pid=$!
  printf '%s\n' "$_pid" > "$THERMALCORE_GUARD_PID"
  chmod 0644 "$THERMALCORE_GUARD_PID"
  printf 'guard started (pid %s)\n' "$_pid"
  return 0
}

guard_stop() {
  if [ -f "$THERMALCORE_GUARD_PID" ]; then
    _pid="$(cat "$THERMALCORE_GUARD_PID" 2>/dev/null)"
    if is_uint "$_pid" && kill -0 "$_pid" 2>/dev/null; then
      kill "$_pid" 2>/dev/null
      _i=0
      while kill -0 "$_pid" 2>/dev/null && [ "$_i" -lt 20 ]; do sleep 0.2; _i=$((_i + 1)); done
      kill -9 "$_pid" 2>/dev/null
      printf 'guard stopped (pid %s)\n' "$_pid"
    else
      printf 'guard not running (stale pidfile)\n'
    fi
    rm -f "$THERMALCORE_GUARD_PID"
  else
    printf 'guard not running\n'
  fi
  return 0
}

# ---------------------------------------------------------------------------
# conflict_modules - print "ID|DOMAINS" for other tuning/thermal modules.
# Domains: thermal | cpu | vm | io.  Read-only; never touches other modules.
# Directories can be overridden via THERMALCORE_MODULES_DIR (for testing).
# ---------------------------------------------------------------------------
conflict_modules() {
  _cm_dirs="${THERMALCORE_MODULES_DIR:-/data/adb/modules /data/adb/ksu/modules}"
  _cm_seen=" "
  for _cm_base in $_cm_dirs; do
    [ -d "$_cm_base" ] || continue
    for _cm_p in "$_cm_base"/*/module.prop; do
      [ -f "$_cm_p" ] || continue
      _cm_id=""; _cm_nm=""; _cm_ds=""; _cm_n=0
      while IFS= read -r _cm_l && [ "$_cm_n" -lt 12 ]; do
        _cm_n=$((_cm_n + 1))
        case "$_cm_l" in
          id=*)          _cm_id="${_cm_l#id=}" ;;
          name=*)        _cm_nm="${_cm_l#name=}" ;;
          description=*) _cm_ds="${_cm_l#description=}" ;;
        esac
      done < "$_cm_p"
      [ "$_cm_id" = "thermal-core" ] && continue
      [ -z "$_cm_id" ] && continue
      case "$_cm_seen" in *" $_cm_id "*) continue ;; esac
      _cm_all="$(print -nr -- "$_cm_id $_cm_nm $_cm_ds" | tr 'A-Z' 'a-z')"
      _cm_dom=""
      case "$_cm_all" in
        *thermal*|*thermald*|*cool*|*frigus*|*ppm*) _cm_dom="$_cm_dom thermal" ;;
      esac
      case "$_cm_all" in
        *governor*|*godspeed*|*magnetar*|*lspeed*|*overclock*|*ucc*|*cpu*|*cpufreq*|*neobattery*) _cm_dom="$_cm_dom cpu" ;;
      esac
      case "$_cm_all" in
        *frosty*|*"kernel tweak"*|*"ram optimizer"*|*swappiness*|*vfs*|*zram*|*lmk*|*memory*|*ram*|*watermark*|*vm*) _cm_dom="$_cm_dom vm" ;;
      esac
      case "$_cm_all" in
        *frosty*|*"kernel tweak"*|*scheduler*|*i/o*|*"io tweak"*|*read_ahead*|*readahead*|*block*) _cm_dom="$_cm_dom io" ;;
      esac
      if [ -z "$_cm_dom" ]; then
        case "$_cm_all" in
          *doze*|*saver*|*perf*) _cm_dom="cpu" ;;
        esac
      fi
      [ -n "$_cm_dom" ] || continue
      str_trim "$_cm_dom"; _cm_dom="$_ST"
      _cm_seen="$_cm_seen$_cm_id "
      print -r -- "$_cm_id|$_cm_dom"
    done
  done
  return 0
}

# ---------------------------------------------------------------------------
# conflict_domains - sets _CD (space separated active domains) and _CD_IDS.
# Respects OVERRIDE_CONFLICTS=1 to force-write shared knobs.
# ---------------------------------------------------------------------------
conflict_domains() {
  _CD=""; _CD_IDS=""
  case "${OVERRIDE_CONFLICTS:-$(config_get OVERRIDE_CONFLICTS 2>/dev/null)}" in
    1|true|on) return 0 ;;
  esac
  while IFS='|' read -r _cd_id _cd_dom; do
    [ -z "$_cd_id" ] && continue
    _CD_IDS="${_CD_IDS:+$_CD_IDS,}$_cd_id"
    for _cd_d in $_cd_dom; do
      case " $_CD " in *" $_cd_d "*) ;; *) _CD="$_CD $_cd_d" ;; esac
    done
  done <<EOF
$(conflict_modules)
EOF
  str_trim "$_CD"; _CD="$_ST"
  return 0
}

# ---------------------------------------------------------------------------
# status_conflicts - report-only list of other tuning/thermal module ids.
# Never touches them; surfaced to the WebUI as a passive warning.
# ---------------------------------------------------------------------------
status_conflicts() {
  _SC_OUT="[]"
  _sc_json=""; _sc_count=0
  while IFS='|' read -r _sc_id _sc_dom; do
    [ -z "$_sc_id" ] && continue
    [ "$_sc_count" -ge 8 ] && break
    json_escape_val "$_sc_id"; _sc_json="$_sc_json\"$_JE\","
    _sc_count=$((_sc_count + 1))
  done <<EOF
$(conflict_modules)
EOF
  case "$_sc_json" in
    "") _SC_OUT="[]" ;;
    *)  _SC_OUT="[${_sc_json%,}]" ;;
  esac
  return 0
}

# ---------------------------------------------------------------------------
# status_json - full status document
# ---------------------------------------------------------------------------
status_json() {
  init_default_config
  _modver=""
  if [ -f "$THERMALCORE_MODDIR/module.prop" ]; then
    while IFS='=' read -r _mk _mv; do
      [ "$_mk" = "version" ] && { _modver="$_mv"; break; }
    done < "$THERMALCORE_MODDIR/module.prop"
  fi
  _dp="$(pidof thermal-cored 2>/dev/null)"; _dp="${_dp%% *}"
  [ -z "$_dp" ] && _dp="$(ps -A 2>/dev/null | grep -v grep | grep thermal-cored | awk 'NR==1{print $2}')"
  [ -n "$_dp" ] && _dalive=true || _dalive=false
  _learning="$(prop_get persist.sys.rianixia.learning_enabled unknown)"
  _debug="$(prop_get persist.sys.rianixia.thermalcore-debug unknown)"
  _uptime_s=0; _up_raw=""
  [ -f "$THERMALCORE_SYSROOT/proc/uptime" ] && IFS= read -r _up_raw < "$THERMALCORE_SYSROOT/proc/uptime"
  case "$_up_raw" in
    *.*) _uptime_s="${_up_raw%%.*}" ;;
    *)   _uptime_s="$_up_raw" ;;
  esac
  is_uint "$_uptime_s" || _uptime_s=0
  _cf_guard=""; _cf_gint=""; _cf_gmax=""; _cf_tcpu=""; _cf_tgpu=""; _cf_tio=""; _cf_tvm=""
  _cf_skmax=""; _cf_skrec=""; _cf_somax=""; _cf_sorec=""; _cf_own=""; _cf_grate=""; _cf_ovr=""
  if [ -f "$THERMALCORE_STATE_FILE" ]; then
    while IFS= read -r _cl; do
      case "$_cl" in
        ENABLE_THERMAL_GUARD=*)        _cf_guard="${_cl#*=}" ;;
        THERMAL_GUARD_INTERVAL=*)      _cf_gint="${_cl#*=}" ;;
        THERMAL_GUARD_BATTERY_MAX_C=*) _cf_gmax="${_cl#*=}" ;;
        THERMAL_GUARD_SKIN_MAX_C=*)    _cf_skmax="${_cl#*=}" ;;
        THERMAL_GUARD_SKIN_RECOVER_C=*) _cf_skrec="${_cl#*=}" ;;
        THERMAL_GUARD_SOC_MAX_C=*)     _cf_somax="${_cl#*=}" ;;
        THERMAL_GUARD_SOC_RECOVER_C=*) _cf_sorec="${_cl#*=}" ;;
        THERMAL_GUARD_RATE_LIMIT_S=*)  _cf_grate="${_cl#*=}" ;;
        THERMAL_OWNERSHIP=*)           _cf_own="${_cl#*=}" ;;
        OVERRIDE_CONFLICTS=*)          _cf_ovr="${_cl#*=}" ;;
        ENABLE_CPU_TWEAKS=*)           _cf_tcpu="${_cl#*=}" ;;
        ENABLE_GPU_TWEAKS=*)           _cf_tgpu="${_cl#*=}" ;;
        ENABLE_IO_TWEAKS=*)            _cf_tio="${_cl#*=}" ;;
        ENABLE_VM_TWEAKS=*)            _cf_tvm="${_cl#*=}" ;;
      esac
    done < "$THERMALCORE_STATE_FILE"
  fi
  [ "$_cf_guard" = "0" ] && _guard_bool=false || _guard_bool=true
  _guard_trig=""; _guard_last=""; _guard_skin_c=""; _guard_soc_c=""; _guard_reason=""
  if [ -f "$THERMALCORE_GUARD_STATE" ]; then
    while IFS= read -r _gl; do
      case "$_gl" in
        triggered=*)  _guard_trig="${_gl#*=}" ;;
        last_check=*) _guard_last="${_gl#*=}" ;;
        skin_c=*)     _guard_skin_c="${_gl#*=}" ;;
        soc_c=*)      _guard_soc_c="${_gl#*=}" ;;
        reason=*)     _guard_reason="${_gl#*=}" ;;
      esac
    done < "$THERMALCORE_GUARD_STATE"
  fi
  [ "$_guard_trig" = "1" ] && _guard_tbool=true || _guard_tbool=false
  is_uint "$_guard_last" || _guard_last=0
  _guard_int="$_cf_gint"; is_uint "$_guard_int" || _guard_int=30
  _guard_max="$_cf_gmax"; is_uint "$_guard_max" || _guard_max=45
  _guard_skmax="$_cf_skmax"; is_uint "$_guard_skmax" || _guard_skmax=43
  _guard_skrec="$_cf_skrec"; is_uint "$_guard_skrec" || _guard_skrec=41
  _guard_somax="$_cf_somax"; is_uint "$_guard_somax" || _guard_somax=80
  _guard_sorec="$_cf_sorec"; is_uint "$_guard_sorec" || _guard_sorec=75
  _guard_rate="$_cf_grate"; is_uint "$_guard_rate" || _guard_rate=60
  [ "$_cf_ovr" = "1" ] && _ovr_bool=true || _ovr_bool=false
  case "$_guard_skin_c" in ''|*[!0-9.-]*) _guard_skin_c=0 ;; esac
  case "$_guard_soc_c" in ''|*[!0-9.-]*) _guard_soc_c=0 ;; esac
  case "$_cf_own" in cooperative|aggressive) ;; *) _cf_own=cooperative ;; esac
  _as_u=0; _as_o=0; _as_j=0; _as_ts=0
  if [ -f "$THERMALCORE_DATA/audio.state" ]; then
    while IFS= read -r _al; do
      case "$_al" in
        underruns=*)    _as_u="${_al#*=}" ;;
        overruns=*)     _as_o="${_al#*=}" ;;
        jitter_max_ms=*) _as_j="${_al#*=}" ;;
        ts=*)           _as_ts="${_al#*=}" ;;
      esac
    done < "$THERMALCORE_DATA/audio.state"
  fi
  is_uint "$_as_u" || _as_u=0
  is_uint "$_as_o" || _as_o=0
  is_uint "$_as_ts" || _as_ts=0
  case "$_as_j" in ''|*[!0-9.-]*) _as_j=0 ;; esac
  _last_backup="$(backup_latest)"
  [ "$_cf_tcpu" = "0" ] && _t_cpu_b=false || _t_cpu_b=true
  [ "$_cf_tgpu" = "0" ] && _t_gpu_b=false || _t_gpu_b=true
  [ "$_cf_tio" = "0" ] && _t_io_b=false || _t_io_b=true
  [ "$_cf_tvm" = "0" ] && _t_vm_b=false || _t_vm_b=true

  _zones="$(_zones_json)"
  read -r ZONES_MAX_C ZONES_MAX_TYPE < "$THERMALCORE_DATA/.zones_max.$$" 2>/dev/null
  rm -f "$THERMALCORE_DATA/.zones_max.$$"
  case "$ZONES_MAX_C" in ''|*[!0-9.-]*) ZONES_MAX_C=0; ZONES_MAX_TYPE=n/a ;; esac
  [ "$ZONES_MAX_C" = "-999" ] && { ZONES_MAX_C=0; ZONES_MAX_TYPE=n/a; }
  _clusters="$(_clusters_json)"
  _storage="$(_storage_json)"
  _gpu="$(_gpu_json)"
  _vm="$(_vm_json)"
  _mem_total=0; _mem_avail=0
  if [ -f "$THERMALCORE_SYSROOT/proc/meminfo" ]; then
    while read -r _mk _mv _mu; do
      case "$_mk" in
        MemTotal:) _mem_total="$_mv" ;;
        MemAvailable:) _mem_avail="$_mv" ;;
      esac
    done < "$THERMALCORE_SYSROOT/proc/meminfo"
  fi
  is_uint "$_mem_total" || _mem_total=0
  is_uint "$_mem_avail" || _mem_avail=0
  _btemp="$(battery_temp_c)"
  _bdir="$(battery_dir)"
  read_val "/sys/class/power_supply/$_bdir/status"; _bstatus="$_RV"
  read_val "/sys/class/power_supply/$_bdir/capacity"; _bcap="$_RV"; is_uint "$_bcap" || _bcap=0
  read_val "/sys/class/power_supply/$_bdir/current_now"; _bcur="$_RV"; is_int "$_bcur" || _bcur=0
  read_val "/sys/class/power_supply/$_bdir/voltage_now"; _bvolt="$_RV"; is_int "$_bvolt" || _bvolt=0
  read_val "/sys/class/power_supply/$_bdir/health"; _bhealth="$_RV"
  _cpu_usage="$(cpu_usage_pct)"

  [ -f "$THERMALCORE_DETECT_CACHE" ] || detect_refresh >/dev/null 2>&1
  _chipset="unknown"; _platform="unknown"; _device="unknown"; _model="unknown"
  _android="unknown"; _kernel="unknown"; _rootmgr="Unknown"; _sdk=0
  _socv="unknown"; _romn="unknown"; _romv="unknown"
  if [ -f "$THERMALCORE_DETECT_CACHE" ]; then
    while IFS='=' read -r _dk _dv; do
      case "$_dk" in
        chipset) _chipset="$_dv" ;;
        platform) _platform="$_dv" ;;
        soc_vendor) _socv="$_dv" ;;
        rom_name) _romn="$_dv" ;;
        rom_version) _romv="$_dv" ;;
        device) _device="$_dv" ;;
        product_model) _model="$_dv" ;;
        android_release) _android="$_dv" ;;
        kernel) _kernel="$_dv" ;;
        root_manager) _rootmgr="$_dv" ;;
        sdk_int) _sdk="$_dv" ;;
      esac
    done < "$THERMALCORE_DETECT_CACHE"
  fi
  is_uint "$_sdk" || _sdk=0

  # adaptive relief snapshot (reads only; relief.state is advisory data)
  _rmode="$(config_get mode "$THERMALCORE_DATA/relief.state" 2>/dev/null)"; _rmode="${_rmode:-none}"
  _rmap="$(config_get mem_avail_pct "$THERMALCORE_DATA/relief.state" 2>/dev/null)"
  is_uint "$_rmap" || _rmap=""
  if [ -z "$_rmap" ] && is_uint "$_mem_total" && [ "${_mem_total:-0}" -gt 0 ] && is_uint "${_mem_avail:-}"; then
    _rmap=$(( _mem_avail * 100 / _mem_total ))
  fi
  [ -n "$_rmap" ] || _rmap=0
  _rr_bool="$(config_get ENABLE_RAM_RELIEF)"; [ "${_rr_bool:-1}" = "0" ] && _rr_bool=false || _rr_bool=true
  _nl_bool="$(config_get NIGHT_LEAN)";        [ "${_nl_bool:-1}" = "0" ] && _nl_bool=false || _nl_bool=true
  status_conflicts

  json_escape_val "${_modver:-2.8.0}"; _jv_modver="$_JE"
  json_escape_val "$_learning"; _jv_learning="$_JE"
  json_escape_val "$_debug"; _jv_debug="$_JE"
  json_escape_val "${_last_backup:-none}"; _jv_backup="$_JE"
  json_escape_val "${_model:-unknown}"; _jv_model="$_JE"
  json_escape_val "${_device:-unknown}"; _jv_device="$_JE"
  json_escape_val "${_chipset:-unknown}"; _jv_chipset="$_JE"
  json_escape_val "${_platform:-unknown}"; _jv_platform="$_JE"
  json_escape_val "${_socv:-unknown}"; _jv_socv="$_JE"
  json_escape_val "${_romn:-unknown}"; _jv_romn="$_JE"
  json_escape_val "${_romv:-unknown}"; _jv_romv="$_JE"
  json_escape_val "${_android:-unknown}"; _jv_android="$_JE"
  json_escape_val "${_kernel:-unknown}"; _jv_kernel="$_JE"
  json_escape_val "${_rootmgr:-Unknown}"; _jv_rootmgr="$_JE"
  json_escape_val "${_bstatus:-unknown}"; _jv_bstatus="$_JE"
  json_escape_val "${_bhealth:-unknown}"; _jv_bhealth="$_JE"
  json_escape_val "${ZONES_MAX_TYPE:-n/a}"; _jv_max_type="$_JE"
  json_escape_val "$_rmode"; _jv_rmode="$_JE"
  json_escape_val "$_cf_own"; _jv_ownership="$_JE"
  json_escape_val "$_guard_reason"; _jv_greason="$_JE"

  cat <<EOF
{
  "module": {
    "id": "thermal-core",
    "version": "${_jv_modver}",
    "profile": "$(current_profile)",
    "uptime_s": ${_uptime_s},
    "daemon": { "pid": ${_dp:-0}, "alive": ${_dalive},
      "learning": "${_jv_learning}", "debug": "${_jv_debug}" },
    "guard": { "enabled": ${_guard_bool}, "triggered": ${_guard_tbool},
      "battery_max_c": ${_guard_max}, "interval_s": ${_guard_int}, "last_check": ${_guard_last},
      "skin_max_c": ${_guard_skmax}, "skin_recover_c": ${_guard_skrec},
      "soc_max_c": ${_guard_somax}, "soc_recover_c": ${_guard_sorec},
      "skin_c": ${_guard_skin_c}, "soc_c": ${_guard_soc_c},
      "rate_limit_s": ${_guard_rate}, "reason": "${_jv_greason}",
      "ownership": "${_jv_ownership}" },
    "toggles": { "cpu": ${_t_cpu_b}, "gpu": ${_t_gpu_b}, "io": ${_t_io_b}, "vm": ${_t_vm_b} },
    "relief": { "enabled": ${_rr_bool}, "night": ${_nl_bool}, "mode": "${_jv_rmode}", "mem_avail_pct": ${_rmap} },
    "audio": { "underruns": ${_as_u}, "overruns": ${_as_o}, "jitter_max_ms": ${_as_j}, "ts": ${_as_ts} },
    "override_conflicts": ${_ovr_bool},
    "latest_backup": "${_jv_backup}"
  },
  "device": {
    "model": "${_jv_model}",
    "device": "${_jv_device}",
    "chipset": "${_jv_chipset}",
    "soc_vendor": "${_jv_socv}",
    "rom": "${_jv_romn} ${_jv_romv}",
    "platform": "${_jv_platform}",
    "android": "${_jv_android}",
    "sdk": ${_sdk:-0},
    "kernel": "${_jv_kernel}",
    "root_manager": "${_jv_rootmgr}",
    "mem_total_mb": $(( ${_mem_total:-0} / 1024 )),
    "mem_avail_mb": $(( ${_mem_avail:-0} / 1024 ))
  },
  "battery": {
    "temp_c": ${_btemp},
    "status": "${_jv_bstatus}",
    "capacity": ${_bcap:-0},
    "current_ua": ${_bcur},
    "voltage_uv": ${_bvolt},
    "health": "${_jv_bhealth}"
  },
  "cpu": {
    "usage_pct": ${_cpu_usage},
    "clusters": ${_clusters}
  },
  "gpu": ${_gpu},
  "thermals": ${_zones},
  "thermal_max_c": ${ZONES_MAX_C},
  "thermal_max_type": "${_jv_max_type}",
  "storage": ${_storage},
  "vm": ${_vm},
  "conflicts": ${_SC_OUT},
  "timestamp": $(now_ts)
}
EOF
}

# ---------------------------------------------------------------------------
# audio_snapshot_once - one-shot FastMixer snapshot (dumpsys media.audio_flinger)
# Writes THERMALCORE_DATA/audio.state: underruns, overruns, jitter_max_ms, ts.
# Never runs in a loop; guarded by timeout and env overrides for tests.
# ---------------------------------------------------------------------------
audio_snapshot_once() {
  [ "${THERMALCORE_AUDIO_SNAPSHOT:-1}" = "1" ] || return 0
  _as_cmd="${THERMALCORE_DUMPSYS:-dumpsys}"
  if [ ! -x "$_as_cmd" ]; then
    command -v "$_as_cmd" >/dev/null 2>&1 || return 0
  fi
  if command -v timeout >/dev/null 2>&1; then
    _as_out="$(timeout 3 "$_as_cmd" media.audio_flinger 2>/dev/null | grep -aE 'FastMixer.*underruns=|FastMixer Timestamp stats:' | head -n 4)"
  else
    _as_out="$("$_as_cmd" media.audio_flinger 2>/dev/null | grep -aE 'FastMixer.*underruns=|FastMixer Timestamp stats:' | head -n 4)"
  fi
  init_dirs
  _as_u=""; _as_o=""; _as_j=""
  if [ -n "$_as_out" ]; then
    _as_line="$(printf '%s\n' "$_as_out" | grep -a 'underruns=' | head -n 1)"
    _as_u="$(printf '%s\n' "$_as_line" | sed -n 's/.*underruns=\([0-9][0-9]*\).*/\1/p')"
    _as_o="$(printf '%s\n' "$_as_line" | sed -n 's/.*overruns=\([0-9][0-9]*\).*/\1/p')"
    _as_j="$(printf '%s\n' "$_as_out" | sed -n 's/.*jitterMs([^)]*max=\([0-9.-][0-9.-]*\).*/\1/p' | head -n 1)"
  fi
  is_uint "$_as_u" || _as_u=0
  is_uint "$_as_o" || _as_o=0
  [ -n "$_as_j" ] || _as_j=0
  cat > "$THERMALCORE_DATA/audio.state.tmp" <<EOF
underruns=$_as_u
overruns=$_as_o
jitter_max_ms=$_as_j
ts=$(now_ts)
EOF
  mv "$THERMALCORE_DATA/audio.state.tmp" "$THERMALCORE_DATA/audio.state"
  chmod 0644 "$THERMALCORE_DATA/audio.state"
  log "audio: snapshot underruns=$_as_u overruns=$_as_o jitter_max_ms=$_as_j"
  return 0
}

# ---------------------------------------------------------------------------
# modem_network_type - current gsm.network.type (env override for tests)
# ---------------------------------------------------------------------------
modem_network_type() {
  if [ -n "${THERMALCORE_GSM_NETWORK_TYPE:-}" ]; then
    print -r -- "$THERMALCORE_GSM_NETWORK_TYPE"
    return 0
  fi
  prop_get gsm.network.type unknown
}

# ---------------------------------------------------------------------------
# modem_diagnostics - read-only, privacy-filtered radio diagnostics.
# Outputs only network type, data registration, RAT, NR state and RSRP/RSRQ.
# Never prints operator, cell id, channel, IMEI, ICCID or phone number.
# ---------------------------------------------------------------------------
modem_diagnostics() {
  _md_cmd="${THERMALCORE_DUMPSYS:-dumpsys}"
  _md_net="$(modem_network_type)"
  _md_reg=""; _md_tech=""; _md_nr=""; _md_bw=""
  _md_lte_rsrp=""; _md_lte_rsrq=""; _md_nr_rsrp=""; _md_nr_rsrq=""
  _md_svc=""; _md_sig=""
  if [ -x "$_md_cmd" ] || command -v "$_md_cmd" >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
      _md_lines="$(timeout 4 "$_md_cmd" telephony.registry 2>/dev/null | grep -aE 'mServiceState=|mSignalStrength=' | head -n 6)"
    else
      _md_lines="$("$_md_cmd" telephony.registry 2>/dev/null | grep -aE 'mServiceState=|mSignalStrength=' | head -n 6)"
    fi
    _md_svc="$(printf '%s\n' "$_md_lines" | grep -a 'mServiceState=' | head -n 1)"
    _md_sig="$(printf '%s\n' "$_md_lines" | grep -a 'mSignalStrength=' | head -n 1)"
  fi
  if [ -n "$_md_svc" ]; then
    _md_reg="$(printf '%s' "$_md_svc" | grep -oE 'mDataRegState=[0-9]+\([A-Z_]+\)' | head -n 1 | sed 's/.*(\(.*\)).*/\1/')"
    _md_tech="$(printf '%s' "$_md_svc" | grep -oE 'getRilDataRadioTechnology=[0-9]+\([A-Z0-9_]+\)' | head -n 1 | sed 's/.*(\(.*\)).*/\1/')"
    _md_nr="$(printf '%s' "$_md_svc" | grep -oE 'nrState=[A-Za-z0-9_]+' | head -n 1 | cut -d= -f2)"
    _md_bw="$(printf '%s' "$_md_svc" | grep -oE 'mCellBandwidths=\[[0-9,]+\]' | head -n 1)"
  fi
  if [ -n "$_md_sig" ]; then
    _md_lte_line="$(printf '%s' "$_md_sig" | tr ',{}' '\n\n\n' | grep -a 'CellSignalStrengthLte' | head -n 1)"
    _md_nr_line="$(printf '%s' "$_md_sig" | tr ',{}' '\n\n\n' | grep -aE 'SignalStrengthNr|mNr=' | head -n 1)"
    _md_lte_rsrp="$(printf '%s' "$_md_lte_line" | grep -oE 'rsrp=-?[0-9]+' | head -n 1 | cut -d= -f2)"
    _md_lte_rsrq="$(printf '%s' "$_md_lte_line" | grep -oE 'rsrq=-?[0-9]+' | head -n 1 | cut -d= -f2)"
    _md_nr_rsrp="$(printf '%s' "$_md_nr_line" | grep -oE 'ssRsrp ?= ?-?[0-9]+|rsrp=-?[0-9]+' | head -n 1 | grep -oE -- '-?[0-9]+$')"
    _md_nr_rsrq="$(printf '%s' "$_md_nr_line" | grep -oE 'ssRsrq ?= ?-?[0-9]+|rsrq=-?[0-9]+' | head -n 1 | grep -oE -- '-?[0-9]+$')"
  fi
  for _md_v in _md_lte_rsrp _md_lte_rsrq _md_nr_rsrp _md_nr_rsrq; do
    eval "_md_cur=\${$_md_v}"
    case "$_md_cur" in
      -*) : ;;
      *) eval "$_md_v=''" ;;
    esac
  done
  [ -n "$_md_reg" ] || _md_reg="unknown"
  [ -n "$_md_tech" ] || _md_tech="unknown"
  print -r -- "network type   : $_md_net"
  print -r -- "data state     : $_md_reg"
  print -r -- "data RAT       : $_md_tech"
  print -r -- "NR state       : ${_md_nr:-n/a}"
  print -r -- "LTE RSRP/RSRQ  : ${_md_lte_rsrp:-n/a} / ${_md_lte_rsrq:-n/a} dBm"
  print -r -- "NR  RSRP/RSRQ  : ${_md_nr_rsrp:-n/a} / ${_md_nr_rsrq:-n/a} dBm"
  _md_warn=""
  case "$_md_net" in
    *NR*|*5G*|*nr*)
      for _md_r in "$_md_nr_rsrp" "$_md_lte_rsrp"; do
        case "$_md_r" in
          -*) [ "$_md_r" -le -110 ] && _md_warn="modem-heavy" ;;
        esac
      done
      ;;
  esac
  if [ -n "$_md_warn" ]; then
    print -r -- "warning        : modem-heavy (NR with weak RSRP <= -110 dBm); radio may add heat/latency — change network mode manually, ThermalCore never does"
  else
    print -r -- "modem load hint: normal"
  fi
  print -r -- "note           : read-only diagnostics; no network mode or radio settings changed"
  return 0
}

# ---------------------------------------------------------------------------
# trace helpers - lightweight CSV sampling for before/after measurements
# ---------------------------------------------------------------------------
trace_interval() {
  _ti_screen=255
  if command -v relief_screen >/dev/null 2>&1; then
    relief_screen; _ti_screen="${_SCREEN:-255}"
  fi
  if [ "$_ti_screen" = "0" ]; then
    print -r -- "${THERMALCORE_TRACE_IDLE_INTERVAL:-30}"
  else
    print -r -- "${THERMALCORE_TRACE_ACTIVE_INTERVAL:-5}"
  fi
}

trace_sample_row() {
  _ts_now="$(now_ts)"
  guard_sample_temps
  _ts_bat="$(battery_temp_c)"
  _ts_skin=""; if [ -n "$_GT_SKIN_T" ]; then tenths_to_c_val "$_GT_SKIN_T"; _ts_skin="$_TC"; fi
  _ts_soc="";  if [ -n "$_GT_SOC_T" ];  then tenths_to_c_val "$_GT_SOC_T";  _ts_soc="$_TC";  fi
  _ts_guard="$(config_get triggered "$THERMALCORE_GUARD_STATE" 2>/dev/null)"
  [ "$_ts_guard" = "1" ] || _ts_guard=0
  read_val /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq; _ts_c0_cur="${_RV:-0}"
  read_val /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq; _ts_c0_max="${_RV:-0}"
  read_val /sys/devices/system/cpu/cpufreq/policy0/scaling_governor; _ts_c0_gov="${_RV:-unknown}"
  read_val /sys/devices/system/cpu/cpufreq/policy4/scaling_cur_freq; _ts_c4_cur="${_RV:-0}"
  read_val /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq; _ts_c4_max="${_RV:-0}"
  read_val /sys/devices/system/cpu/cpufreq/policy4/scaling_governor; _ts_c4_gov="${_RV:-unknown}"
  print -r -- "$_ts_now,${_ts_skin:-},${_ts_bat},${_ts_soc:-},${_ts_guard},${_ts_c0_cur},${_ts_c0_max},${_ts_c0_gov},${_ts_c4_cur},${_ts_c4_max},${_ts_c4_gov}"
}

trace_run() {
  _tr_min="${1:-3}"; _tr_out="${2:-}"
  is_uint "$_tr_min" || _tr_min=3
  init_dirs
  [ -n "$_tr_out" ] || _tr_out="$THERMALCORE_LOG_DIR/trace-$(date +%Y%m%d-%H%M%S).csv"
  _tr_dir="${_tr_out%/*}"
  [ "$_tr_dir" = "$_tr_out" ] && _tr_dir="."
  [ -d "$_tr_dir" ] || mkdir -p "$_tr_dir" 2>/dev/null
  {
    print -r -- "ts,skin_c,battery_c,soc_c,guard_triggered,cpu0_cur_khz,cpu0_max_khz,cpu0_governor,cpu4_cur_khz,cpu4_max_khz,cpu4_governor"
  } > "$_tr_out" || return 1
  _tr_start="$(now_ts)"
  _tr_end=$(( _tr_start + _tr_min * 60 ))
  _tr_samples=0
  while :; do
    trace_sample_row >> "$_tr_out"
    _tr_samples=$((_tr_samples + 1))
    [ "$_tr_min" = "0" ] && break
    _tr_now="$(now_ts)"
    [ "$_tr_now" -ge "$_tr_end" ] && break
    _tr_iv="$(trace_interval)"
    is_uint "$_tr_iv" || _tr_iv=5
    [ "$_tr_iv" -lt 1 ] && _tr_iv=1
    _tr_rem=$(( _tr_end - _tr_now ))
    [ "$_tr_rem" -gt 0 ] && [ "$_tr_rem" -lt "$_tr_iv" ] && _tr_iv="$_tr_rem"
    sleep "$_tr_iv"
  done
  if command -v audio_snapshot_once >/dev/null 2>&1; then
    audio_snapshot_once >/dev/null 2>&1
  fi
  _tr_u="$(config_get underruns "$THERMALCORE_DATA/audio.state" 2>/dev/null)"
  _tr_o="$(config_get overruns "$THERMALCORE_DATA/audio.state" 2>/dev/null)"
  _tr_j="$(config_get jitter_max_ms "$THERMALCORE_DATA/audio.state" 2>/dev/null)"
  {
    print -r -- "# samples=$_tr_samples"
    print -r -- "# audio_underruns=${_tr_u:-0}"
    print -r -- "# audio_overruns=${_tr_o:-0}"
    print -r -- "# audio_jitter_max_ms=${_tr_j:-0}"
  } >> "$_tr_out"
  print -r -- "$_tr_out"
  log "trace: $_tr_samples sample(s) written to $_tr_out"
  return 0
}

# ---------------------------------------------------------------------------
# module_prop_set_status - rewrite description line with run state
# ---------------------------------------------------------------------------
module_prop_set_status() {
  [ -n "$THERMALCORE_NO_DESC_SYNC" ] && return 1
  _mp="$THERMALCORE_MODDIR/module.prop"
  [ -f "$_mp" ] || return 1
  # only a real install keeps the pristine module.prop.orig copy from customize.sh
  [ -f "$THERMALCORE_MODDIR/module.prop.orig" ] || return 1
  _mp_orig_desc="Universal thermal & power core by ridhzxlabs — AI engine, adaptive profiles, live WebUI, thermal guard, auto-rollback."
  _mp_prof="$(config_get CURRENT_PROFILE 2>/dev/null)"
  case "$_mp_prof" in
    battery_saver) _mp_state='🔋 Battery Saver · CPU ≤75% · GPU ≤60%' ;;
    smartherm)     _mp_state='❄️ SmartTherm · CPU ≤88% · GPU ≤80%' ;;
    performance)   _mp_state='🚀 Performance · full clocks · low latency' ;;
    gaming)        _mp_state='🎮 Gaming · GPU floor · sustained caps' ;;
    custom)        _mp_state='🛠️ Custom · tuned from the WebUI' ;;
    *)             _mp_state='✅ Balanced · CPU ≤95% · GPU ≤90%' ;;
  esac
  _mp_pid="$(pidof thermal-cored 2>/dev/null | awk '{print $1}')"
  if [ -n "$_mp_pid" ]; then
    _mp_state="$_mp_state · running"
  else
    _mp_state="$_mp_state · daemon off"
  fi
  # escape sed replacement delimiters & ampersands
  _mp_desc="[$_mp_state] $_mp_orig_desc"
  _mp_desc="$(printf '%s' "$_mp_desc" | sed -e 's/[&\\/]/\\&/g')"
  sed -i "s/^description=.*/description=${_mp_desc}/" "$_mp" 2>/dev/null
}
