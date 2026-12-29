///| Fast single-pass Python analyzer matching src/sentinel2/analyze.py.

pub struct SymbolFact {
  name : String
  qualname : String
  kind : String
  line : Int
  end_line : Int
  complexity : Int
  length : Int
}

pub struct ImportFact {
  target : String
  kind : String
}

pub struct PythonAnalysis {
  symbols : Array[SymbolFact]
  imports : Array[ImportFact]
  needs_fallback : Bool
}

fn is_ident_start(c : UInt16) -> Bool {
  (c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()) ||
  (c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16()) ||
  c == '_'.to_int().to_uint16()
}

fn is_ident_cont(c : UInt16) -> Bool {
  is_ident_start(c) ||
  (c >= '0'.to_int().to_uint16() && c <= '9'.to_int().to_uint16())
}

fn trim_slice(s : String, start : Int, end : Int) -> String {
  let mut a = start
  let mut b = end
  while a < b && (s[a] == ' '.to_int().to_uint16() || s[a] == '\t'.to_int().to_uint16() || s[a] == '\r'.to_int().to_uint16()) {
    a = a + 1
  }
  while b > a && (s[b - 1] == ' '.to_int().to_uint16() || s[b - 1] == '\t'.to_int().to_uint16() || s[b - 1] == '\r'.to_int().to_uint16()) {
    b = b - 1
  }
  slice_str(s, a, b)
}

fn split_lines_raw(text : String) -> Array[String] {
  let lines : Array[String] = []
  let n = text.length()
  let mut start = 0
  while start < n {
    let mut end = start
    while end < n && text[end] != '\n'.to_int().to_uint16() && text[end] != '\r'.to_int().to_uint16() {
      end = end + 1
    }
    lines.push(slice_str(text, start, end))
    if end < n && text[end] == '\r'.to_int().to_uint16() && end + 1 < n && text[end + 1] == '\n'.to_int().to_uint16() {
      start = end + 2
    } else {
      start = end + 1
    }
  }
  lines
}

fn line_indent(line : String) -> Int {
  let n = line.length()
  let mut i = 0
  while i < n {
    if line[i] == ' '.to_int().to_uint16() {
      i = i + 1
    } else if line[i] == '\t'.to_int().to_uint16() {
      i = i + 4
    } else {
      break
    }
  }
  i
}

fn first_non_space(line : String) -> Int {
  let n = line.length()
  let mut i = 0
  while i < n && (line[i] == ' '.to_int().to_uint16() || line[i] == '\t'.to_int().to_uint16()) {
    i = i + 1
  }
  i
}

fn read_ident(s : String, pos : Int) -> (String, Int) {
  let n = s.length()
  if pos >= n || not(is_ident_start(s[pos])) {
    return ("", pos)
  }
  let mut j = pos + 1
  while j < n && is_ident_cont(s[j]) {
    j = j + 1
  }
  (slice_str(s, pos, j), j)
}

fn count_branch_tokens(line : String, start : Int) -> Int {
  // Count cyclomatic complexity increments on a single Python statement line:
  // if, elif, for, while, except, and, or
  let n = line.length()
  let mut score = 0
  let mut i = start
  let mut in_single = false
  let mut in_double = false
  while i < n {
    let c = line[i]
    if in_single {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '\''.to_int().to_uint16() { in_single = false }
      i = i + 1
      continue
    }
    if in_double {
      if c == '\\'.to_int().to_uint16() { i = i + 2; continue }
      if c == '"'.to_int().to_uint16() { in_double = false }
      i = i + 1
      continue
    }
    if c == '#'.to_int().to_uint16() {
      break
    }
    if c == '\''.to_int().to_uint16() { in_single = true; i = i + 1; continue }
    if c == '"'.to_int().to_uint16() { in_double = true; i = i + 1; continue }
    if is_ident_start(c) {
      let (tok, next_i) = read_ident(line, i)
      if tok == "if" || tok == "elif" || tok == "for" || tok == "while" || tok == "except" || tok == "and" || tok == "or" {
        score = score + 1
      }
      i = next_i
      continue
    }
    i = i + 1
  }
  score
}

fn module_parts_for_path(rel_path : String) -> Array[String] {
  let parts : Array[String] = []
  let n = rel_path.length()
  let mut start = 0
  for i = 0; i <= n; i = i + 1 {
    if i == n || rel_path[i] == '/'.to_int().to_uint16() {
      if i > start {
        parts.push(slice_str(rel_path, start, i))
      }
      start = i + 1
    }
  }
  if parts.length() > 0 {
    let last = parts[parts.length() - 1]
    if last == "__init__.py" {
      ignore(parts.pop())
    } else if last.length() > 3 && match_at(last, last.length() - 3, ".py") {
      parts[parts.length() - 1] = slice_str(last, 0, last.length() - 3)
    }
  }
  // Drop leading "src" if present? No, match module_name_for_path
  parts
}

fn join_parts(parts : Array[String], limit : Int) -> String {
  let sb = StringBuilder::new()
  for i = 0; i < limit; i = i + 1 {
    if i > 0 { sb.write_char('.') }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///| Analyze a Python source file in a single pass.
pub fn analyze_python(rel_path : String, text : String) -> PythonAnalysis {
  let lines = split_lines_raw(text)
  let symbols : Array[SymbolFact] = []
  let imports : Array[ImportFact] = []
  let seen_imports : Map[String, Bool] = Map::new()

  let mod_parts = module_parts_for_path(rel_path)
  let is_pkg = rel_path.length() >= 11 && match_at(rel_path, rel_path.length() - 11, "__init__.py")
  let pkg_len = if is_pkg { mod_parts.length() } else if mod_parts.length() > 0 { mod_parts.length() - 1 } else { 0 }

  // Scope stack: (indent, qualname, is_class, symbol_index)
  let stack : Array[(Int, String, Bool, Int)] = []
  let mut in_triple_single = false
  let mut in_triple_double = false
  let mut paren_depth = 0

  for idx = 0; idx < lines.length(); idx = idx + 1 {
    let line = lines[idx]
    let line_num = idx + 1
    let fn_pos = first_non_space(line)
    if fn_pos >= line.length() {
      continue
    }
    if line[fn_pos] == '#'.to_int().to_uint16() {
      continue
    }

    // Track triple-quoted docstrings/strings
    if in_triple_single {
      if contains_ci(line, "'''") { in_triple_single = false }
      continue
    }
    if in_triple_double {
      if contains_ci(line, "\"\"\"") { in_triple_double = false }
      continue
    }
    if match_at(line, fn_pos, "\"\"\"") {
      let rest = slice_str(line, fn_pos + 3, line.length())
      if not(contains_ci(rest, "\"\"\"")) {
        in_triple_double = true
      }
      let ind = line_indent(line)
      for s = 0; s < stack.length(); s = s + 1 {
        let (s_ind, _, _, sym_idx) = stack[s]
        if ind > s_ind {
          let prev = symbols[sym_idx]
          symbols[sym_idx] = { ..prev, end_line: line_num, length: line_num - prev.line + 1 }
        }
      }
      continue
    }
    if match_at(line, fn_pos, "'''") {
      let rest = slice_str(line, fn_pos + 3, line.length())
      if not(contains_ci(rest, "'''")) {
        in_triple_single = true
      }
      continue
    }

    // Check for multi-line expressions/signatures or complex syntax that need exact Python AST
    if paren_depth > 0 {
      return { symbols: [], imports: [], needs_fallback: true }
    }
    let mut in_s = false
    let mut in_d = false
    for ci = fn_pos; ci < line.length(); ci = ci + 1 {
      let ch = line[ci]
      if in_s {
        if ch == '\\'.to_int().to_uint16() { continue }
        if ch == '\''.to_int().to_uint16() { in_s = false }
      } else if in_d {
        if ch == '\\'.to_int().to_uint16() { continue }
        if ch == '"'.to_int().to_uint16() { in_d = false }
      } else {
        if ch == '#'.to_int().to_uint16() { break }
        if ch == '\''.to_int().to_uint16() { in_s = true }
        else if ch == '"'.to_int().to_uint16() { in_d = true }
        else if ch == '('.to_int().to_uint16() || ch == '['.to_int().to_uint16() || ch == '{'.to_int().to_uint16() { paren_depth = paren_depth + 1 }
        else if ch == ')'.to_int().to_uint16() || ch == ']'.to_int().to_uint16() || ch == '}'.to_int().to_uint16() { paren_depth = paren_depth - 1 }
      }
    }
    if paren_depth != 0 || in_s || in_d {
      return { symbols: [], imports: [], needs_fallback: true }
    }
    if match_at(line, fn_pos, "match ") || match_at(line, fn_pos, "@") {
      return { symbols: [], imports: [], needs_fallback: true }
    }

    let ind = line_indent(line)
    // Pop scopes with indent >= current indent
    while stack.length() > 0 {
      let (top_ind, _, _, _) = stack[stack.length() - 1]
      if ind <= top_ind {
        ignore(stack.pop())
      } else {
        break
      }
    }

    // Update end_line of all open scopes
    for s = 0; s < stack.length(); s = s + 1 {
      let (_, _, _, sym_idx) = stack[s]
      let prev = symbols[sym_idx]
      symbols[sym_idx] = { ..prev, end_line: line_num, length: line_num - prev.line + 1 }
    }

    // Check for class / def / async def
    if match_at(line, fn_pos, "class ") {
      let (name, _) = read_ident(line, fn_pos + 6)
      if name.length() > 0 {
        let parent = if stack.length() > 0 { stack[stack.length() - 1].1 } else { "" }
        let qual = if parent.length() > 0 { parent + "." + name } else { name }
        let sym_idx = symbols.length()
        symbols.push({
          name,
          qualname: qual,
          kind: "class",
          line: line_num,
          end_line: line_num,
          complexity: 0,
          length: 1,
        })
        stack.push((ind, qual, true, sym_idx))
        continue
      }
    } else if match_at(line, fn_pos, "def ") || match_at(line, fn_pos, "async def ") {
      let name_pos = if match_at(line, fn_pos, "def ") { fn_pos + 4 } else { fn_pos + 10 }
      let (name, _) = read_ident(line, name_pos)
      if name.length() > 0 {
        let (parent, in_class) = if stack.length() > 0 {
          let top = stack[stack.length() - 1]
          (top.1, top.2)
        } else {
          ("", false)
        }
        let qual = if parent.length() > 0 { parent + "." + name } else { name }
        let kind = if in_class { "method" } else { "function" }
        let sym_idx = symbols.length()
        symbols.push({
          name,
          qualname: qual,
          kind,
          line: line_num,
          end_line: line_num,
          complexity: 1,
          length: 1,
        })
        stack.push((ind, qual, false, sym_idx))
        continue
      }
    } else if match_at(line, fn_pos, "import ") {
      let rest = trim_slice(line, fn_pos + 7, line.length())
      // Split by comma
      let mut p = 0
      let rn = rest.length()
      while p < rn {
        let mut q = p
        while q < rn && rest[q] != ','.to_int().to_uint16() && rest[q] != '#'.to_int().to_uint16() {
          q = q + 1
        }
        let item = trim_slice(rest, p, q)
        // Strip " as ..."
        let mut sp = 0
        while sp < item.length() && item[sp] != ' '.to_int().to_uint16() { sp = sp + 1 }
        let target = slice_str(item, 0, sp)
        if target.length() > 0 {
          let key = target + "|import"
          if not(seen_imports.contains(key)) {
            seen_imports.set(key, true)
            imports.push({ target, kind: "import" })
          }
        }
        if q < rn && rest[q] == '#'.to_int().to_uint16() { break }
        p = q + 1
      }
    } else if match_at(line, fn_pos, "from ") {
      let rest = trim_slice(line, fn_pos + 5, line.length())
      // Find " import "
      let mut imp_pos = -1
      for i = 0; i + 8 <= rest.length(); i = i + 1 {
        if match_at(rest, i, " import ") {
          imp_pos = i
          break
        }
      }
      if imp_pos > 0 {
        let mod_raw = trim_slice(rest, 0, imp_pos)
        let names_raw = trim_slice(rest, imp_pos + 8, rest.length())
        // Count leading dots
        let mut dots = 0
        while dots < mod_raw.length() && mod_raw[dots] == '.'.to_int().to_uint16() {
          dots = dots + 1
        }
        let mod_tail = slice_str(mod_raw, dots, mod_raw.length())
        let resolved = if dots > 0 {
          let trim = dots - 1
          let keep = if trim <= pkg_len { pkg_len - trim } else { 0 }
          let base = join_parts(mod_parts, keep)
          if base.length() > 0 && mod_tail.length() > 0 {
            base + "." + mod_tail
          } else if base.length() > 0 {
            base
          } else {
            mod_tail
          }
        } else {
          mod_tail
        }
        if resolved.length() > 0 {
          let key = resolved + "|from"
          if not(seen_imports.contains(key)) {
            seen_imports.set(key, true)
            imports.push({ target: resolved, kind: "from" })
          }
          // Parse imported names
          let mut p = 0
          let nn = names_raw.length()
          while p < nn {
            while p < nn && (names_raw[p] == ' '.to_int().to_uint16() || names_raw[p] == '('.to_int().to_uint16() || names_raw[p] == ','.to_int().to_uint16()) {
              p = p + 1
            }
            if p >= nn || names_raw[p] == '#'.to_int().to_uint16() || names_raw[p] == ')'.to_int().to_uint16() {
              break
            }
            let (nm, next_p) = read_ident(names_raw, p)
            if nm.length() > 0 && nm != "as" {
              let full = resolved + "." + nm
              let fkey = full + "|from"
              if not(seen_imports.contains(fkey)) {
                seen_imports.set(fkey, true)
                imports.push({ target: full, kind: "from" })
              }
            }
            // Skip to next comma
            p = next_p
            while p < nn && names_raw[p] != ','.to_int().to_uint16() && names_raw[p] != '#'.to_int().to_uint16() {
              p = p + 1
            }
          }
        }
      }
    }

    // Add complexity to innermost enclosing function/method (not class!)
    if stack.length() > 0 {
      let (_, _, is_cls, sym_idx) = stack[stack.length() - 1]
      if not(is_cls) {
        let delta = count_branch_tokens(line, fn_pos)
        if delta > 0 {
          let prev = symbols[sym_idx]
          symbols[sym_idx] = { ..prev, complexity: prev.complexity + delta }
        }
      }
    }
  }

  // Sort imports lexicographically by (target, kind)
  imports.sort_by(fn(a, b) {
    let c = a.target.compare(b.target)
    if c != 0 { c } else { a.kind.compare(b.kind) }
  })

  { symbols, imports, needs_fallback: false }
}
