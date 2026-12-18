#!/usr/bin/env bash
# e-ultra/lib/codegen.sh — plain-English code scaffolding + templates
# Requires: helper_box, ask_input, _tty_read, color vars from parent e script

E_PROJECTS_DIR="${HOME}/e-projects"

_codegen_detect() {
  local q="${1,,}"
  [[ "$q" =~ (build|make|create|generate|write|code)[[:space:]]+(me[[:space:]]+)?(a[[:space:]]+|an[[:space:]]+|the[[:space:]]+|some[[:space:]]*)?(code|script|program|app|game|simulation|something|thing|tool) ]] && return 0
  [[ "$q" =~ (i[[:space:]]want|i[[:space:]]need|give[[:space:]]me)[[:space:]].*(that|which|to)[[:space:]]*(moves|bounces|shows|displays|calculates|does|runs|draws|animates) ]] && return 0
  [[ "$q" =~ (bouncing[[:space:]]ball|gravity|physics[[:space:]]sim|canvas[[:space:]]demo|html5[[:space:]]game|pygame|particle|animation) ]] && return 0
  [[ "$q" =~ (add[[:space:]]gravity|add[[:space:]]graphics|add[[:space:]]physics|moves[[:space:]]up[[:space:]]and[[:space:]]down) ]] && return 0
  return 1
}

_codegen_detect_lang() {
  local q=" ${1,,} "
  q="${q//[^a-z0-9+]/ }"
  [[ "$q" =~ \ (python|py|pypy)\  ]]                   && echo "python"  && return
  [[ "$q" =~ \ (html|html5|canvas|javascript|js)\  ]]  && echo "html"    && return
  [[ "$q" =~ \ (bash|shell|sh)\  ]]                    && echo "bash"    && return
  [[ "$q" =~ \ (c\+\+|cpp)\  ]]                        && echo "cpp"     && return
  [[ "$q" =~ (ball|bounce|bouncing|gravity|physics|animation|game|moving|moves) ]] && echo "html" && return
  echo ""
}

_tpl_ball_html() {
cat << 'TPL'
<!DOCTYPE html>
<html><head><meta charset="utf-8">
<title>Bouncing Ball</title>
<style>
  body { margin:0; background:#0a0e1a; display:flex; flex-direction:column;
         align-items:center; padding:16px; font-family:monospace; color:#a8d8ff; }
  canvas { border:1px solid #2a3a5a; border-radius:8px; display:block; }
  .controls { margin:10px 0; display:flex; gap:12px; align-items:center; flex-wrap:wrap; }
  button { background:#1a2a4a; color:#a8d8ff; border:1px solid #2a3a5a;
           padding:5px 14px; border-radius:4px; cursor:pointer; }
  button:hover { background:#2a3a5a; }
  label { font-size:12px; }
  input[type=range] { width:80px; }
</style></head><body>
<h2 style="margin:0 0 8px">⚽ Bouncing Ball — Physics + Graphics</h2>
<canvas id="c" width="640" height="420"></canvas>
<div class="controls">
  <button onclick="addBall()">+ Ball</button>
  <button onclick="balls=[]">Clear</button>
  <button onclick="paused=!paused" id="pb">Pause</button>
  <label>Gravity <input id="g" type="range" min="0.05" max="2.5" step="0.05" value="0.5"></label>
  <label>Bounce  <input id="b" type="range" min="0.3"  max="0.98" step="0.01" value="0.78"></label>
  <label>Friction<input id="f" type="range" min="0.8"  max="1.0"  step="0.005" value="0.995"></label>
</div>
<script>
const c = document.getElementById('c'), ctx = c.getContext('2d');
const W = c.width, H = c.height;
const COLORS = ['#a8d8ff','#6fa8ff','#c8f0a8','#f0a8c8','#f0d8a8','#d8a8f0','#f0f0a8'];
let balls = [], paused = false;

function Ball(x, y, r, color) {
  return { x, y, vx:(Math.random()-0.5)*6, vy:0, r, color,
           trail:[], spin:0, spinRate:(Math.random()-0.5)*0.3 };
}

function addBall() {
  const r = 12 + Math.random()*22;
  balls.push(Ball(r + Math.random()*(W-2*r), r*2,
    r, COLORS[balls.length % COLORS.length]));
}
addBall(); addBall(); // start with 2 balls

function update() {
  const grav = +document.getElementById('g').value;
  const bounce = +document.getElementById('b').value;
  const friction = +document.getElementById('f').value;

  for (const b of balls) {
    b.vy += grav;
    b.vx *= friction;
    b.vy *= friction;
    b.x  += b.vx;
    b.y  += b.vy;
    b.spin += b.spinRate;

    if (b.y + b.r > H) { b.y = H - b.r; b.vy = -Math.abs(b.vy) * bounce; b.vx *= 0.92; }
    if (b.y - b.r < 0) { b.y = b.r;     b.vy =  Math.abs(b.vy) * bounce; }
    if (b.x + b.r > W) { b.x = W - b.r; b.vx = -Math.abs(b.vx) * bounce; }
    if (b.x - b.r < 0) { b.x = b.r;     b.vx =  Math.abs(b.vx) * bounce; }

    // Simple ball-ball collisions
    for (const o of balls) {
      if (o === b) continue;
      const dx = o.x - b.x, dy = o.y - b.y;
      const dist = Math.hypot(dx, dy);
      if (dist < b.r + o.r && dist > 0) {
        const nx = dx/dist, ny = dy/dist;
        const relV = (b.vx - o.vx)*nx + (b.vy - o.vy)*ny;
        if (relV > 0) {
          b.vx -= relV * nx; b.vy -= relV * ny;
          o.vx += relV * nx; o.vy += relV * ny;
        }
        const overlap = (b.r + o.r - dist) / 2;
        b.x -= overlap*nx; b.y -= overlap*ny;
        o.x += overlap*nx; o.y += overlap*ny;
      }
    }

    b.trail.push({x:b.x, y:b.y});
    if (b.trail.length > 22) b.trail.shift();
  }
}

function draw() {
  // Dark fade
  ctx.fillStyle = 'rgba(10,14,26,0.30)';
  ctx.fillRect(0,0,W,H);

  for (const b of balls) {
    // Trail
    for (let i=0; i<b.trail.length; i++) {
      const t = b.trail[i], a = i/b.trail.length;
      ctx.beginPath();
      ctx.arc(t.x, t.y, b.r * a * 0.6, 0, Math.PI*2);
      const hex = Math.floor(a*0.35*255).toString(16).padStart(2,'0');
      ctx.fillStyle = b.color + hex;
      ctx.fill();
    }

    // Shadow
    ctx.beginPath();
    ctx.ellipse(b.x, H-4, b.r*0.9, b.r*0.25, 0, 0, Math.PI*2);
    ctx.fillStyle = 'rgba(0,0,0,0.3)';
    ctx.fill();

    // Ball body with spin-shifted gradient
    ctx.save();
    ctx.translate(b.x, b.y);
    ctx.rotate(b.spin);
    const grad = ctx.createRadialGradient(-b.r*0.3,-b.r*0.35,b.r*0.05, 0,0,b.r);
    grad.addColorStop(0,'rgba(255,255,255,0.75)');
    grad.addColorStop(0.4, b.color);
    grad.addColorStop(1,'rgba(0,0,0,0.5)');
    ctx.beginPath();
    ctx.arc(0,0,b.r,0,Math.PI*2);
    ctx.fillStyle = grad;
    ctx.fill();
    // Specular dot
    ctx.beginPath();
    ctx.arc(-b.r*0.3,-b.r*0.35,b.r*0.18,0,Math.PI*2);
    ctx.fillStyle = 'rgba(255,255,255,0.55)';
    ctx.fill();
    ctx.restore();
  }

  // HUD
  ctx.fillStyle = 'rgba(168,216,255,0.6)';
  ctx.font = '11px monospace';
  ctx.fillText(`balls: ${balls.length}  |  click canvas to add`, 8, 16);
}

c.addEventListener('click', e => {
  const rect = c.getBoundingClientRect();
  const r = 12 + Math.random()*20;
  balls.push({...Ball(e.clientX-rect.left, e.clientY-rect.top, r,
    COLORS[balls.length%COLORS.length])});
});

document.getElementById('pb').addEventListener('click', function(){
  this.textContent = paused ? 'Pause' : 'Resume';
});

function loop() {
  if (!paused) update();
  draw();
  requestAnimationFrame(loop);
}
loop();
</script></body></html>
TPL
}

_tpl_cli_bash() {
  local name="${1:-script}"
  cat << TPL
#!/usr/bin/env bash
# ${name} — generated by e ultra
set -euo pipefail

C0='\033[0m'; CB='\033[1m'; CG='\033[32m'; CY='\033[33m'; CL='\033[38;5;117m'

usage() {
  echo -e "Usage: \${0##*/} [options] [args]"
  echo -e "  -h, --help   Show this help"
  exit 0
}

[[ "\${1:-}" =~ ^(-h|--help)$ ]] && usage

echo -e "\${CL}${name}\${C0}"
echo -e "\${CL}────────────────────────────────\${C0}"

# TODO: replace with your logic
echo -e "\${CY}No logic yet — edit me!\${C0}"

echo -e "\${CG}Done.\${C0}"
TPL
}

_tpl_cli_python() {
  local name="${1:-script}"
  cat << TPL
#!/usr/bin/env python3
"""${name} — generated by e ultra"""

import sys
import argparse


def main() -> None:
    parser = argparse.ArgumentParser(description="${name}")
    parser.add_argument("--verbose", "-v", action="store_true", help="verbose output")
    args = parser.parse_args()

    print("\\033[38;5;117m${name}\\033[0m")
    # TODO: replace with your logic
    print("\\033[33mNo logic yet — edit me!\\033[0m")
    print("\\033[32mDone.\\033[0m")


if __name__ == "__main__":
    main()
TPL
}

# the local model to ask: the one you picked (e ultra set ai_model NAME). Left at
# the default, qwen2.5-coder, when this computer has other models but not that
# one: the first one it has (no big download, and it works if the default is
# ever retired)
_codegen_model() {
  local m="${E_SET[ai_model]:-qwen2.5-coder}" have
  if [[ "$m" == qwen2.5-coder ]] && command -v ollama &>/dev/null; then
    have=$(ollama list 2>/dev/null | awk 'NR > 1 && $1 != "" { print $1 }') || have=""
    if [[ -n "$have" ]] && ! grep -q '^qwen2\.5-coder\(:\|$\)' <<< "$have"; then m="${have%%$'\n'*}"; fi
  fi
  printf '%s\n' "$m"
}

# start the Ollama server if it isn't running, and download the model the first time
_codegen_ollama_ready() {
  local m="$1" i
  if ! ollama list >/dev/null 2>&1; then
    (nohup ollama serve >/dev/null 2>&1 &)
    for (( i = 0; i < 15; i++ )); do ollama list >/dev/null 2>&1 && break; sleep 1; done
  fi
  ollama list 2>/dev/null | awk 'NR > 1 { print $1 }' | grep -q "^${m}\(:\|$\)" && return 0
  echo -e "  ${CL}$(_t 'Downloading the %s model. This happens once and can take a while...' "$m")${C0}" >&2
  ollama pull "$m" >&2
}

# write code for DESC; with "ai" as the second word, ask the AI instead of using a template
_codegen_run() {
  local desc="$1" force_ai="${2:-}"
  local lang
  lang=$(_codegen_detect_lang "$desc")

  if [[ -z "$lang" && -n "$force_ai" ]]; then lang="ai"
  elif [[ -z "$lang" ]]; then
    local sel
    sel=$(helper_box "e — Code Gen" \
      "What should I build? \"${desc:0:50}\"" \
      "HTML5 / Canvas  (animations, games, physics demos)" \
      "Python  (scripts, automation, data)" \
      "Bash    (shell scripts, system tools)" \
      "Let AI choose   (requires Ollama or E_ULTRA_CODEGEN_CMD)")
    case "$sel" in
      1) lang="html"   ;;
      2) lang="python" ;;
      3) lang="bash"   ;;
      4) lang="ai"     ;;
      *) return 0      ;;
    esac
  fi

  local slug ext
  slug=$(echo "$desc" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' \
         | sed 's/^-//;s/-$//' | cut -c1-40)
  case "$lang" in html) ext="html" ;; python) ext="py" ;; bash) ext="sh" ;; cpp) ext="cpp" ;; *) ext="txt" ;; esac
  slug="${slug:-generated}"

  mkdir -p "$E_PROJECTS_DIR"
  local outfile="${E_PROJECTS_DIR}/${slug}.${ext}"
  if [[ -f "$outfile" ]]; then
    outfile="${E_PROJECTS_DIR}/${slug}-$(date +%s).${ext}"
  fi

  local used_ai=false
  if [[ "$lang" == "ai" || -n "$force_ai" || -n "${E_ULTRA_CODEGEN_CMD:-}" ]]; then
    local ai_out=""
    if [[ -n "${E_ULTRA_CODEGEN_CMD:-}" ]]; then
      ai_out=$("${E_ULTRA_CODEGEN_CMD}" "$desc" 2>/dev/null) || true
    elif command -v ollama &>/dev/null; then
      local model; model=$(_codegen_model)
      _codegen_ollama_ready "$model"
      echo -e "  ${CL}$(_t 'Asking %s (Ollama)...' "$model")${C0}" >&2
      ai_out=$(ollama run "$model" \
        "Write complete working code for: ${desc}. Output only the code, no explanation." \
        2>/dev/null) || true
    fi
    if [[ -n "$ai_out" ]]; then
      printf '%s\n' "$ai_out" | sed '/^```/d' > "$outfile"
      used_ai=true
      [[ "$lang" == "ai" ]] && lang="$ext"
    else
      echo -e "  ${CY}$(_t 'AI unavailable, using the built-in template.')${C0}" >&2
      [[ "$lang" == "ai" ]] && lang="html"
    fi
  fi

  if ! $used_ai; then
    case "$lang" in
      html)   _tpl_ball_html         > "$outfile" ;;
      python) _tpl_cli_python "$slug" > "$outfile"; chmod +x "$outfile" ;;
      bash)   _tpl_cli_bash   "$slug" > "$outfile"; chmod +x "$outfile" ;;
      *)      echo -e "  ${CY}$(_t 'e has no starter template for that. An AI helper can write it: e install claude code')${C0}"
              return 1 ;;
    esac
  fi

  local lines
  lines=$(wc -l < "$outfile" 2>/dev/null || echo "?")
  echo -e "\n  ${CG}✓${C0}  ${CB}${outfile##*/}${C0}  ${CD}($(_t '%s lines' "$lines"))${C0}"
  echo -e "  ${CD}${outfile}${C0}\n"

  local reply
  if $used_ai && [[ "$ext" != "html" ]]; then
    echo -e "  ${CY}$(_t 'This code was written by an AI model. Read it before running it.')${C0}"
    printf "  %s %s " "$(_t 'Run it now?')" "$(_t '[y/N]')"
    _tty_read reply "n"
  else
    printf "  ${CY}%s${C0} %s " "$(_t 'Open it now?')" "$(_t '[Y/n]')"
    _tty_read reply "y"
  fi
  _is_yes "$reply" || { echo -e "  $(_t 'Saved to %s' "${CL}${outfile}${C0}")"; return 0; }

  case "$ext" in
    html) ${E_OPEN_CMD:-xdg-open} "$outfile" >/dev/null 2>&1 & ;;
    py)   python3  "$outfile"              ;;
    sh)   bash     "$outfile"              ;;
  esac
}
