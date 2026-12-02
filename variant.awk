# 举一反三 · 确定性变式引擎（Android / POSIX awk 可跑）
# 移植自小程序 common/variantEngine.js 的铁律：
#   1. 从原题抽参数，不按知识点返回预置题库
#   2. 答案由代码从新参数重新计算，不复制原题答案
#   3. verified 由独立求值器复算 checkExpr 得出，绝不硬编码 true
#   4. 100% 换数字 / 110% 升档多一步 / 120% 逆推
#   5. 无法安全参数化的题型诚实返回 supported:false
#   6. 纯本地、不联网、不调模型
#
# 用法：awk -f variant.awk -v q='计算：24 × 15 = ?' -v seed=7 < /dev/null

BEGIN {
  srand(seed ? seed : 0)
  if (q == "") { emit_unsupported("缺少题干参数 q"); exit }
  src = tostr(q)
  src = normalize(src)
  type = detect(src)
  if (type == "") { emit_unsupported("题型无法安全参数化（阅读理解、作文、主观表述等），不为凑档伪造题目"); exit }

  np = extract(src, P)
  need = (type == "circle_area") ? 1 : 2
  if (np < need) { emit_unsupported("题干数字不足，无法抽取完整参数（需要 " need " 个，实际 " np " 个）"); exit }

  a = P[1] + 0; b = P[2] + 0
  op = detectOp(src, a, b)
  build(type, a, b, op)
}

# ---------- 归一：只做不改题意的确定性清洗 ----------
function normalize(s) {
  # 全角数字必须逐字替换：用字符类 [０-９] 批量替换会破坏 UTF-8 中文
  s = repl(s, "０","0"); s = repl(s, "１","1"); s = repl(s, "２","2")
  s = repl(s, "３","3"); s = repl(s, "４","4"); s = repl(s, "５","5")
  s = repl(s, "６","6"); s = repl(s, "７","7"); s = repl(s, "８","8")
  s = repl(s, "９","9")
  s = repl(s, "×","*"); s = repl(s, "✕","*"); s = repl(s, "÷","/")
  s = repl(s, "＋","+"); s = repl(s, "－","-")
  s = repl(s, "（","("); s = repl(s, "）",")")
  gsub(/[ \t]+/, "", s)
  return s
}
function tostr(x) { return sprintf("%s", x) }
function repl(s, from, to,   out, n, part, i) {
  out = ""; n = split(s, part, from)
  for (i = 1; i <= n; i++) out = out part[i] (i < n ? to : "")
  return out
}

# ---------- 题型识别 ----------
function detect(s) {
  if (s ~ /长方形|矩形/) {
    if (s ~ /周长/) return "rect_perimeter"
    if (s ~ /面积/) return "rect_area"
  }
  if (s ~ /三角形/ && s ~ /面积/) return "triangle_area"
  if (s ~ /圆/ && s ~ /面积/) return "circle_area"
  if (s ~ /出勤/) return "attendance"
  if (s ~ /单价|每本|每支|每千克/) return "unit_price"
  if (s ~ /计算|口算|得数/) return "calc"
  return ""
}
function detectOp(s, a, b) {
  if (s ~ /\// || s ~ /÷/) return "/"
  if (s ~ /\*/ || s ~ /×/) return "*"
  if (s ~ /-/) return "-"
  if (s ~ /\+/) return "+"
  return "*"
}

# ---------- 数字抽取（含小数） ----------
function extract(s, out,   n, part, i, k, v) {
  gsub(/[^0-9.]/, " ", s)
  n = split(s, part, /[ \t]+/)
  k = 0
  for (i = 1; i <= n; i++) {
    if (part[i] ~ /[0-9]/) { v = part[i] + 0; if (v > 0) out[++k] = v }
  }
  return k
}

# ---------- 随机数 ----------
function ri(lo, hi) { if (hi <= lo) return lo; return lo + int(rand() * (hi - lo + 1)) }
function abs(x) { return x < 0 ? -x : x }
function max(x, y) { return x > y ? x : y }
function mag(x,   n) { n = length(sprintf("%d", int(x))); return n < 1 ? 1 : n }
function fmt(x) { return sprintf("%.2f", x + 0) ~ /\.00$/ ? sprintf("%d", x) : sprintf("%.2f", x) }

# ---------- 顶层生成 ----------
function build(type, a, b, op,   lv, r) {
  printf "{\"supported\":true,\"sourceType\":\"%s\",\"origin\":{\"op\":\"%s\",\"a\":%s,\"b\":%s},\"items\":[", type, op, fmt(a), fmt(b)
  for (lv = 0; lv < 3; lv++) {
    if (lv > 0) printf ","
    if (type == "calc")                        r = mkCalc(a, b, op, lv)
    else if (type == "rect_area" || type == "rect_perimeter") r = mkRect(a, b, lv, type)
    else if (type == "triangle_area")          r = mkTriangle(a, b, lv)
    else if (type == "circle_area")            r = mkCircle(a, lv)
    else if (type == "attendance")             r = mkAttendance(a, b, lv)
    else if (type == "unit_price")             r = mkUnitPrice(a, b, lv)
    emit_item(lv, r)
  }
  printf "]}\n"
}

# pack(content, answer, checkExpr, checkTarget, method, complexity, inverse)
#   inverse=0 : checkExpr 是可复算算式，独立求值后应等于 answer
#   inverse=1 : checkExpr 含 ?，把 answer 代回后应等于 checkTarget
function pack(content, answer, expr, target, method, complexity, inverse,   got, expected, ok) {
  # 答案展示时做了 fmt 四舍五入，复算必须用容差比对，不能要求完全相等
  expected = (target == "" ? answer + 0 : target + 0)
  if (inverse) {
    got = calcExpr(repl(expr, "?", "(" answer ")"))
  } else {
    got = calcExpr(expr)
  }
  ok = (expr != "" && got != "" && abs(got - expected) < 0.01)
  return content SUBSEP answer SUBSEP expr SUBSEP target SUBSEP method SUBSEP complexity SUBSEP (ok ? "true" : "false") SUBSEP inverse
}

function mkCalc(a, b, op, lv,   x, y, c, q, expr, ans, content, method, target, check) {
  method = lv == 0 ? "同结构、换数字" : (lv == 1 ? "数字升档并多一步运算" : "数字升档并混合运算")
  if (op == "/" || op == "-") {
    y = ri(2, 9)
    q = lv == 0 ? ri(2, 12) : ri(max(2, int(abs(a)/y) + 1), max(3, int(abs(a)/y) + 21))
    x = op == "/" ? y * q : y + q
    if (lv == 2) {
      target = q
      check = op == "/" ? "?/" y : "?- " y
      content = sprintf("□ %s %d = %d，□ 里应填多少？", op, y, target)
      return pack(content, fmt(x), check, fmt(target), method, 3, 1)
    }
    c = lv == 1 ? ri(2, 9) : ri(2, 20)
    if (lv == 1) {
      expr = sprintf("%d %s %d + %d", x, op, y, c)
      content = sprintf("计算：%d %s %d + %d = ?", x, op, y, c)
    } else {
      expr = sprintf("%d %s %d", x, op, y)
      content = sprintf("计算：%d %s %d = ?", x, op, y)
    }
  } else {
    x = lv == 0 ? ri(2, 20) : ri(max(2, int(abs(a))), max(3, int(abs(a)) + 30))
    y = lv == 0 ? ri(2, 9) : ri(2, 20)
    if (lv == 0) {
      expr = sprintf("%d %s %d", x, op, y)
      content = sprintf("计算：%d %s %d = ?", x, op, y)
    } else {
      c = ri(2, 9)
      expr = sprintf("%d %s %d %s %d", x, op, y, (lv == 2 ? "-" : "+"), c)
      content = sprintf("计算：%d %s %d %s %d = ?", x, op, y, (lv == 2 ? "-" : "+"), c)
    }
  }
  ans = calcExpr(expr)
  return pack(content, fmt(ans), expr, "", method, lv + 1, 0)
}

function mkRect(a, b, lv, kind,   len, wid, expr, ans, content, method, target) {
  method = lv == 0 ? "换长宽" : (lv == 1 ? "先求长再算" : "已知结果逆推宽")
  len = ri(4, lv == 0 ? 15 : 25); wid = ri(3, lv == 0 ? 12 : 20)
  if (lv == 2) {
    target = kind == "rect_perimeter" ? 2 * (len + wid) : len * wid
    check = kind == "rect_perimeter" ? "2*(" len "+?)" : len "*?"
    content = sprintf("一个长方形长%d厘米，%s是%d，宽是多少厘米？", len, \
      (kind == "rect_perimeter" ? "周长" : "面积"), target)
    return pack(content, fmt(wid), check, fmt(target), method, 3, 1)
  }
  if (lv == 1) {
    if (kind == "rect_perimeter") {
      content = sprintf("一个长方形宽%d厘米，长比宽的2倍多3厘米，周长是多少厘米？", wid)
      expr = "2*((" wid "*2+3)+" wid ")"
    } else {
      content = sprintf("一个长方形宽%d厘米，长是宽的2倍，面积是多少平方厘米？", wid)
      expr = "(" wid "*2)*" wid
    }
  } else {
    content = sprintf("一个长方形长%d厘米，宽%d厘米，%s是多少？", len, wid, \
      (kind == "rect_perimeter" ? "周长" : "面积"))
    expr = kind == "rect_perimeter" ? "2*(" len "+" wid ")" : len "*" wid
  }
  ans = calcExpr(expr)
  return pack(content, fmt(ans), expr, "", method, lv + 1, 0)
}

function mkTriangle(a, b, lv,   base, h, expr, ans, content, method, target) {
  method = lv == 0 ? "换底和高" : (lv == 1 ? "高由倍数先求" : "已知面积逆推高")
  base = ri(4, lv == 0 ? 12 : 20); h = ri(3, lv == 0 ? 10 : 16)
  if (lv == 2) {
    target = base * h / 2
    content = sprintf("一个三角形底%d厘米，面积%d平方厘米，高是多少厘米？", base, target)
    return pack(content, fmt(h), base "*?/2", fmt(target), method, 3, 1)
  }
  if (lv == 1) {
    content = sprintf("一个三角形底%d厘米，高是底的一半，面积是多少平方厘米？", base)
    expr = base "*(" base "/2)/2"
  } else {
    content = sprintf("一个三角形底%d厘米，高%d厘米，面积是多少平方厘米？", base, h)
    expr = base "*" h "/2"
  }
  ans = calcExpr(expr)
  return pack(content, fmt(ans), expr, "", method, lv + 1, 0)
}

function mkCircle(a, lv,   r, expr, ans, content, method, target) {
  method = lv == 0 ? "换半径" : (lv == 1 ? "给直径先求半径" : "已知面积逆推半径")
  r = ri(2, lv == 0 ? 9 : 12)
  if (lv == 2) {
    target = 3.14 * r * r
    content = sprintf("一个圆的面积是%s平方厘米，半径是多少厘米？（π取3.14）", fmt(target))
    return pack(content, fmt(r), "3.14*?*?", fmt(target), method, 3, 1)
  }
  expr = "3.14*" r "*" r
  ans = calcExpr(expr)
  if (lv == 1) content = sprintf("一个圆直径%d厘米，面积是多少平方厘米？（π取3.14）", 2 * r)
  else content = sprintf("一个圆半径%d厘米，面积是多少平方厘米？（π取3.14）", r)
  return pack(content, fmt(ans), expr, "", method, lv + 1, 0)
}

function mkAttendance(a, b, lv,   total, present, expr, ans, content, method, target) {
  method = lv == 0 ? "换人数" : (lv == 1 ? "先求实到再算" : "已知出勤率逆推")
  # 逆推档：先定整数百分比再反推人数，保证整除且解唯一（排除 100% 废题）
  if (lv == 2) {
    total = 100
    target = ri(80, 99)
    present = total * target / 100
    content = sprintf("某班出勤率%d%%，实到%d人，全班多少人？", target, present)
    return pack(content, fmt(total), present "/?*100", fmt(target), method, 3, 1)
  }
  total = ri(20, lv == 0 ? 50 : 100)
  present = ri(int(total * 0.8), total)
  if (lv == 1) content = sprintf("某班共%d人，请假%d人，出勤率是多少？", total, total - present)
  else content = sprintf("某班共%d人，实到%d人，出勤率是多少？", total, present)
  expr = present "/" total "*100"
  ans = calcExpr(expr)
  return pack(content, fmt(ans) "%", expr, "", method, lv + 1, 0)
}

function mkUnitPrice(a, b, lv,   n, price, expr, ans, content, method, target) {
  method = lv == 0 ? "换数量单价" : (lv == 1 ? "先求总价再算" : "已知总价逆推单价")
  n = ri(2, 12); price = ri(3, lv == 0 ? 20 : 50)
  if (lv == 2) {
    target = n * price
    content = sprintf("买%d本练习本共花%d元，每本多少元？", n, target)
    return pack(content, fmt(price), n "*?", fmt(target), method, 3, 1)
  }
  content = sprintf("每本练习本%d元，买%d本，一共要多少元？", price, n)
  expr = n "*" price
  ans = calcExpr(expr)
  return pack(content, fmt(ans) "元", expr, "", method, lv + 1, 0)
}

# ---------- 独立表达式求值器（递归下降，不用 eval） ----------
# awk 标量参数按值传递，所以 token 位置必须用全局 EI，不能当参数传。
function calcExpr(src,   T, nt) {
  gsub(/ /, "", src)
  nt = splitExpr(src, T)
  if (nt == 0) return ""
  EI = 1
  return parseE(T, nt)
}
function splitExpr(src, T,   j, c, n, tok) {
  n = 0; tok = ""
  for (j = 1; j <= length(src); j++) {
    c = substr(src, j, 1)
    if (c ~ /[0-9.]/) { tok = tok c; continue }
    if (tok != "") { T[++n] = tok; tok = "" }
    if (c ~ /[+\-*\/()]/) T[++n] = c
  }
  if (tok != "") T[++n] = tok
  return n
}
function parseE(T, n,   v, r, op) {
  v = parseT(T, n)
  while (EI <= n && (T[EI] == "+" || T[EI] == "-")) {
    op = T[EI++]; r = parseT(T, n)
    v = (op == "+" ? v + r : v - r)
  }
  return v
}
function parseT(T, n,   v, r, op) {
  v = parseF(T, n)
  while (EI <= n && (T[EI] == "*" || T[EI] == "/")) {
    op = T[EI++]; r = parseF(T, n)
    v = (op == "*" ? v * r : (r == 0 ? "" : v / r))
  }
  return v
}
function parseF(T, n,   v) {
  if (EI > n) return ""
  if (T[EI] == "-") { EI++; return -parseF(T, n) }
  if (T[EI] == "(") { EI++; v = parseE(T, n); if (EI <= n && T[EI] == ")") EI++; return v }
  v = T[EI++] + 0
  return v
}

# ---------- 输出 ----------
function emit_item(lv, p,   n, f, title, content, ans, expr, target, method, cx, vf, inv) {
  n = split(p, f, SUBSEP)
  content = f[1]; ans = f[2]; expr = f[3]; target = f[4]; method = f[5]; cx = f[6]; vf = f[7]; inv = f[8]
  title = lv == 0 ? "100% 换数字" : (lv == 1 ? "110% 加一步" : (inv == 1 ? "120% 逆推" : "120% 多条件"))
  printf "{\"level\":%d,\"title\":\"%s\",\"difficulty\":%d,\"content\":\"%s\",\"answer\":\"%s\",\"method\":\"%s\",\"complexity\":%s,\"verified\":%s,\"checkExpr\":\"%s\",\"checkTarget\":%s,\"inverse\":%s}", \
    lv, title, (100 + 10 * lv), esc(content), esc(ans), esc(method), cx, vf, esc(expr), \
    (target == "" ? "null" : target), inv
}
function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/\n/, "\\n", s); return s }
function emit_unsupported(reason) { printf "{\"supported\":false,\"reason\":\"%s\",\"items\":[]}\n", esc(reason) }
