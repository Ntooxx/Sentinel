///| Fast single-pass brace-language (JS/TS/Go/Rust/Java/C/C++) function & complexity analyzer.

fn count_brace_branches(line : String) -> Int {
  let n = line.length()
  let mut score = 0
  let mut i = 0
  let mut in_s = false
  let mut in_d = false
  let mut in_bt = false
  while i < n {
    let c = line[i]
    if in_s {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '\''.to_int().to_uint16() { in_s = false }
      i = i + 1; continue
    }
    if in_d {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '"'.to_int().to_uint16() { in_d = false }
      i = i + 1; continue
    }
    if in_bt {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '`'.to_int().to_uint16() { in_bt = false }
      i = i + 1; continue
    }
    if c == '/'.to_int().to_uint16() && i + 1 < n && line[i + 1] == '/'.to_int().to_uint16() {
      break
    }
    if c == '\''.to_int().to_uint16() { in_s = true; i = i + 1; continue }
    if c == '"'.to_int().to_uint16() { in_d = true; i = i + 1; continue }
    if c == '`'.to_int().to_uint16() { in_bt = true; i = i + 1; continue }
    if c == '&'.to_int().to_uint16() && i + 1 < n && line[i + 1] == '&'.to_int().to_uint16() {
      score = score + 1; i = i + 2; continue
    }
    if c == '|'.to_int().to_uint16() && i + 1 < n && line[i + 1] == '|'.to_int().to_uint16() {
      score = score + 1; i = i + 2; continue
    }
    if is_ident_start(c) {
      let (tok, next_i) = read_ident(line, i)
      if tok == "if" || tok == "for" || tok == "while" || tok == "case" || tok == "catch" {
        score = score + 1
      }
      i = next_i
      continue
    }
    i = i + 1
  }
  score
}

fn brace_delta(line : String) -> Int {
  let n = line.length()
  let mut delta = 0
  let mut i = 0
  let mut in_s = false
  let mut in_d = false
  let mut in_bt = false
  while i < n {
    let c = line[i]
    if in_s {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '\''.to_int().to_uint16() { in_s = false }
      i = i + 1; continue
    }
    if in_d {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '"'.to_int().to_uint16() { in_d = false }
      i = i + 1; continue
    }
    if in_bt {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '`'.to_int().to_uint16() { in_bt = false }
      i = i + 1; continue
    }
    if c == '/'.to_int().to_uint16() && i + 1 < n && line[i + 1] == '/'.to_int().to_uint16() {
      break
    }
    if c == '\''.to_int().to_uint16() { in_s = true; i = i + 1; continue }
    if c == '"'.to_int().to_uint16() { in_d = true; i = i + 1; continue }
    if c == '`'.to_int().to_uint16() { in_bt = true; i = i + 1; continue }
    if c == '{'.to_int().to_uint16() { delta = delta + 1 }
    else if c == '}'.to_int().to_uint16() { delta = delta - 1 }
    i = i + 1
  }
  delta
}

fn detect_brace_func_name(line : String, fn_pos : Int, lang : String) -> String {
  // JS / TS: function foo(, async function foo(, export function foo(, const foo = (...) => {
  if lang == "javascript" || lang == "typescript" {
    let mut p = fn_pos
    if match_at(line, p, "export ") { p = p + 7 }
    if match_at(line, p, "default ") { p = p + 8 }
    if match_at(line, p, "async ") { p = p + 6 }
    if match_at(line, p, "function ") {
      let (name, _) = read_ident(line, p + 9)
      if name.length() > 0 { return name }
    }
    if match_at(line, p, "const ") || match_at(line, p, "let ") || match_at(line, p, "var ") {
      let off = if match_at(line, p, "const ") { 6 } else { 4 }
      let (name, next_p) = read_ident(line, p + off)
      if name.length() > 0 && contains_ci(slice_str(line, next_p, line.length()), "=>") && contains_ci(line, "{") {
        return name
      }
    }
  } else if lang == "go" {
    if match_at(line, fn_pos, "func ") {
      let mut p = fn_pos + 5
      if p < line.length() && line[p] == '('.to_int().to_uint16() {
        while p < line.length() && line[p] != ')'.to_int().to_uint16() { p = p + 1 }
        p = p + 1
        while p < line.length() && line[p] == ' '.to_int().to_uint16() { p = p + 1 }
      }
      let (name, _) = read_ident(line, p)
      if name.length() > 0 { return name }
    }
  } else if lang == "rust" {
    let mut p = fn_pos
    if match_at(line, p, "pub ") { p = p + 4 }
    if match_at(line, p, "async ") { p = p + 6 }
    if match_at(line, p, "fn ") {
      let (name, _) = read_ident(line, p + 3)
      if name.length() > 0 { return name }
    }
  }
  ""
}

///| Extract functions with line, end_line, length, and cyclomatic complexity for brace languages.
pub fn analyze_brace_language(lang : String, text : String) -> Array[SymbolFact] {
  let lines = split_lines_raw(text)
  let symbols : Array[SymbolFact] = []
  let mut depth = 0
  // Active function: (start_depth, sym_idx)
  let mut active_idx = -1
  let mut active_depth = 0

  for idx = 0; idx < lines.length(); idx = idx + 1 {
    let line = lines[idx]
    let line_num = idx + 1
    let fn_pos = first_non_space(line)
    if fn_pos >= line.length() { continue }
    let d = brace_delta(line)

    if active_idx < 0 {
      let name = detect_brace_func_name(line, fn_pos, lang)
      if name.length() > 0 && d > 0 {
        active_idx = symbols.length()
        active_depth = depth
        symbols.push({
          name,
          qualname: name,
          kind: "function",
          line: line_num,
          end_line: line_num,
          complexity: 1 + count_brace_branches(line),
          length: 1,
        })
      }
      depth = depth + d
      if depth < 0 { depth = 0 }
    } else {
      let prev = symbols[active_idx]
      let br = count_brace_branches(line)
      symbols[active_idx] = {
        ..prev,
        end_line: line_num,
        length: line_num - prev.line + 1,
        complexity: prev.complexity + br,
      }
      depth = depth + d
      if depth < 0 { depth = 0 }
      if depth <= active_depth {
        active_idx = -1
      }
    }
  }
  symbols
}
