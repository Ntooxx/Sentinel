///| In-memory repository analyzer, findings detector, and quality scorer
///  for the Sentinel 2.0 WASM web demo (zero Pyodide, zero SQLite).

pub struct WebFileInput {
  path : String
  content : String
}

fn ends_with(s : String, suffix : String) -> Bool {
  let sl = s.length()
  let fl = suffix.length()
  if fl > sl { return false }
  match_at(s, sl - fl, suffix)
}

fn basename(path : String) -> String {
  let n = path.length()
  let mut last_slash = -1
  for i = 0; i < n; i = i + 1 {
    if path[i] == '/'.to_int().to_uint16() {
      last_slash = i
    }
  }
  slice_str(path, last_slash + 1, n)
}

fn lower_ascii(s : String) -> String {
  let n = s.length()
  let sb = StringBuilder::new(size_hint=n)
  for i = 0; i < n; i = i + 1 {
    let mut c = s[i]
    if c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16() {
      c = c + 32
    }
    sb.write_char(c.to_int().unsafe_to_char())
  }
  sb.to_string()
}

fn detect_language(path : String) -> String {
  let lp = lower_ascii(path)
  let name = basename(lp)
  if name == "dockerfile" { return "dockerfile" }
  if name == "makefile" { return "makefile" }
  if ends_with(lp, ".py") || ends_with(lp, ".pyi") { return "python" }
  if ends_with(lp, ".ts") || ends_with(lp, ".tsx") { return "typescript" }
  if ends_with(lp, ".js") || ends_with(lp, ".jsx") || ends_with(lp, ".mjs") || ends_with(lp, ".cjs") { return "javascript" }
  if ends_with(lp, ".go") { return "go" }
  if ends_with(lp, ".rs") { return "rust" }
  if ends_with(lp, ".mbt") { return "moonbit" }
  if ends_with(lp, ".java") { return "java" }
  if ends_with(lp, ".c") || ends_with(lp, ".h") { return "c" }
  if ends_with(lp, ".cpp") || ends_with(lp, ".cc") || ends_with(lp, ".hpp") { return "cpp" }
  if ends_with(lp, ".rb") { return "ruby" }
  if ends_with(lp, ".php") { return "php" }
  if ends_with(lp, ".cs") { return "csharp" }
  if ends_with(lp, ".md") || ends_with(lp, ".markdown") { return "markdown" }
  if ends_with(lp, ".json") || ends_with(lp, ".jsonc") { return "json" }
  if ends_with(lp, ".toml") { return "toml" }
  if ends_with(lp, ".yaml") || ends_with(lp, ".yml") { return "yaml" }
  if ends_with(lp, ".html") || ends_with(lp, ".htm") { return "html" }
  if ends_with(lp, ".css") || ends_with(lp, ".scss") { return "css" }
  if ends_with(lp, ".sh") || ends_with(lp, ".bash") { return "shell" }
  "text"
}

fn is_test_path(path : String) -> Bool {
  let lp = lower_ascii(path)
  let name = basename(lp)
  if contains_ci(lp, "/tests/") || contains_ci(lp, "/test/") || contains_ci(lp, "/__tests__/") || match_at(lp, 0, "tests/") || match_at(lp, 0, "test/") {
    return true
  }
  if match_at(name, 0, "test_") || ends_with(name, "_test.py") || ends_with(name, "_test.go") || ends_with(name, ".test.js") || ends_with(name, ".test.ts") || ends_with(name, ".spec.js") || ends_with(name, ".spec.ts") || name == "conftest.py" {
    return true
  }
  false
}

fn is_vendor_path(path : String) -> Bool {
  let lp = lower_ascii(path)
  if contains_ci(lp, "/vendor/") || match_at(lp, 0, "vendor/") ||
     contains_ci(lp, "/third_party/") || match_at(lp, 0, "third_party/") ||
     contains_ci(lp, "/node_modules/") || match_at(lp, 0, "node_modules/") ||
     ends_with(lp, ".min.js") || ends_with(lp, ".min.css") {
    return true
  }
  false
}

fn is_source_lang(lang : String) -> Bool {
  lang == "python" || lang == "javascript" || lang == "typescript" || lang == "go" ||
  lang == "rust" || lang == "moonbit" || lang == "java" || lang == "c" ||
  lang == "cpp" || lang == "ruby" || lang == "php" || lang == "csharp" || lang == "shell"
}

fn band_for_score(score : Int) -> String {
  if score >= 90 { "healthy" }
  else if score >= 80 { "maintained" }
  else if score >= 65 { "adequate" }
  else if score >= 50 { "fragile" }
  else { "at-risk" }
}

fn grade_for_score(score : Int) -> String {
  if score >= 95 { "A+" }
  else if score >= 90 { "A" }
  else if score >= 85 { "A-" }
  else if score >= 80 { "B+" }
  else if score >= 75 { "B" }
  else if score >= 70 { "B-" }
  else if score >= 65 { "C+" }
  else if score >= 60 { "C" }
  else if score >= 50 { "D" }
  else { "F" }
}

struct WebFinding {
  id : String
  severity : String
  dimension : String
  title : String
  path : String
  line : Int
  evidence : String
}

///| Analyze an entire repository in-memory from a tab/record-delimited payload:
///  Line 0: repo_name
///  Followed by blocks:
///    PATH\n<path>\nLEN\n<char_len>\n<content>
///  Returns a complete Sentinel 2.0 report.json string.
pub fn analyze_repo_wasm(payload : String) -> String {
  let n = payload.length()
  let mut pos = 0

  fn read_line() -> String {
    let start = pos
    while pos < n && payload[pos] != '\n'.to_int().to_uint16() {
      pos = pos + 1
    }
    let res = slice_str(payload, start, pos)
    if pos < n { pos = pos + 1 }
    res
  }

  let repo_name = read_line()
  let files : Array[WebFileInput] = []
  while pos < n {
    let path = read_line()
    if path.length() == 0 { break }
    let len_str = read_line()
    let mut clen = 0
    for i = 0; i < len_str.length(); i = i + 1 {
      let c = len_str[i].to_int()
      if c >= 48 && c <= 57 { clen = clen * 10 + (c - 48) }
    }
    let end = if pos + clen <= n { pos + clen } else { n }
    let content = slice_str(payload, pos, end)
    pos = end
    if pos < n && payload[pos] == '\n'.to_int().to_uint16() { pos = pos + 1 }
    files.push({ path, content })
  }

  let mut source_files = 0
  let mut test_files = 0
  let mut total_lines = 0
  let mut total_todos = 0
  let mut has_readme = false
  let mut has_license = false
  let mut has_ci = false
  let mut has_manifest = false
  let mut secret_count = 0
  let mut dangerous_count = 0
  let mut debug_count = 0
  let mut high_complexity_count = 0
  let mut long_func_count = 0
  let mut oversized_files = 0
  let mut broken_links_count = 0
  let mut cycle_count = 0
  let findings : Array[WebFinding] = []
  let lang_counts : Map[String, Int] = Map::new()
  let lang_lines : Map[String, Int] = Map::new()
  let mut source_lines_total = 0
  let all_paths : Map[String, Bool] = Map::new()
  let mod_to_path : Map[String, String] = Map::new()
  let py_edges : Map[String, Array[String]] = Map::new()

  for i = 0; i < files.length(); i = i + 1 {
    let p = files[i].path
    all_paths.set(p, true)
    if ends_with(lower_ascii(p), ".py") {
      let mp = module_parts_for_path(p)
      let mod_name = join_parts(mp, mp.length())
      if mod_name.length() > 0 {
        mod_to_path.set(mod_name, p)
      }
    }
  }

  for i = 0; i < files.length(); i = i + 1 {
    let f = files[i]
    let lang = detect_language(f.path)
    let lp = lower_ascii(f.path)
    let name = basename(lp)
    let lines = count_lines(f.content)
    let todos = count_todos(f.content)
    total_lines = total_lines + lines
    total_todos = total_todos + todos

    if match_at(name, 0, "readme") { has_readme = true }
    if name == "license" || name == "licence" || match_at(name, 0, "license.") { has_license = true }
    if contains_ci(lp, ".github/workflows/") || name == ".gitlab-ci.yml" { has_ci = true }
    if name == "pyproject.toml" || name == "package.json" || name == "cargo.toml" || name == "go.mod" || name == "moon.mod" || name == "moon.mod.json" {
      has_manifest = true
    }

    let is_vendor = is_vendor_path(f.path)
    let is_test = !is_vendor && is_test_path(f.path)
    let is_src = !is_vendor && is_source_lang(lang) && !is_test
    if is_test {
      test_files = test_files + 1
    } else if is_src {
      source_files = source_files + 1
      source_lines_total = source_lines_total + lines
      let prev_c = match lang_counts.get(lang) { Some(v) => v; None => 0 }
      lang_counts.set(lang, prev_c + 1)
      let prev_l = match lang_lines.get(lang) { Some(v) => v; None => 0 }
      lang_lines.set(lang, prev_l + lines)
    }

    if is_src && lines > 500 {
      oversized_files = oversized_files + 1
      findings.push({
        id: "maintainability.oversized_file",
        severity: if lines > 900 { "high" } else { "medium" },
        dimension: "maintainability",
        title: "Oversized source file (" + lines.to_string() + " lines)",
        path: f.path,
        line: 1,
        evidence: lines.to_string() + " lines",
      })
    }

    if lang == "python" && is_src {
      let py = analyze_python(f.path, f.content)
      let targets : Array[String] = []
      for im = 0; im < py.imports.length(); im = im + 1 {
        let t = py.imports[im].target
        match mod_to_path.get(t) {
          Some(tp) => if tp != f.path { targets.push(tp) }
          None => ()
        }
      }
      if targets.length() > 0 {
        py_edges.set(f.path, targets)
      }
      for s = 0; s < py.symbols.length(); s = s + 1 {
        let sym = py.symbols[s]
        if sym.kind != "class" && sym.complexity > 15 {
          high_complexity_count = high_complexity_count + 1
          findings.push({
            id: "maintainability.high_complexity",
            severity: if sym.complexity > 25 { "high" } else { "medium" },
            dimension: "maintainability",
            title: "High cyclomatic complexity in " + sym.qualname + " (" + sym.complexity.to_string() + ")",
            path: f.path,
            line: sym.line,
            evidence: "complexity " + sym.complexity.to_string() + ", length " + sym.length.to_string(),
          })
        }
      }
    } else if is_src && (lang == "javascript" || lang == "typescript" || lang == "go" || lang == "rust") {
      let syms = analyze_brace_language(lang, f.content)
      for s = 0; s < syms.length(); s = s + 1 {
        let sym = syms[s]
        if sym.complexity > 15 {
          high_complexity_count = high_complexity_count + 1
          findings.push({
            id: "maintainability.high_complexity",
            severity: if sym.complexity > 25 { "high" } else { "medium" },
            dimension: "maintainability",
            title: "High complexity in " + sym.qualname + "() (" + sym.complexity.to_string() + ")",
            path: f.path,
            line: sym.line,
            evidence: "complexity " + sym.complexity.to_string() + ", " + sym.length.to_string() + " lines",
          })
        } else if sym.length > 120 {
          long_func_count = long_func_count + 1
          findings.push({
            id: "maintainability.long_function",
            severity: if sym.length > 220 { "high" } else { "medium" },
            dimension: "maintainability",
            title: "Long function " + sym.qualname + "() (" + sym.length.to_string() + " lines)",
            path: f.path,
            line: sym.line,
            evidence: sym.length.to_string() + " lines, complexity " + sym.complexity.to_string(),
          })
        }
      }
    }

    if is_src || lang == "json" || lang == "yaml" || lang == "toml" {
      let secs = find_secrets(f.content, 5)
      for k = 0; k < secs.length(); k = k + 1 {
        secret_count = secret_count + 1
        findings.push({
          id: "security.secret",
          severity: "high",
          dimension: "security",
          title: "Possible " + secs[k].kind,
          path: f.path,
          line: secs[k].line,
          evidence: secs[k].redacted,
        })
      }
    }

    if is_src {
      let dang = find_dangerous_patterns(f.content, 10)
      for k = 0; k < dang.length(); k = k + 1 {
        dangerous_count = dangerous_count + 1
        findings.push({
          id: "security.dangerous_call",
          severity: "medium",
          dimension: "security",
          title: "Dangerous call: " + dang[k].kind,
          path: f.path,
          line: dang[k].line,
          evidence: dang[k].kind,
        })
      }
      let dbg = find_debug_patterns(f.content, 5)
      for k = 0; k < dbg.length(); k = k + 1 {
        debug_count = debug_count + 1
        findings.push({
          id: "security.debug_enabled",
          severity: "medium",
          dimension: "security",
          title: dbg[k].kind,
          path: f.path,
          line: dbg[k].line,
          evidence: dbg[k].kind,
        })
      }
    }
    if lang == "markdown" && !is_vendor {
      // Check relative markdown links [text](target)
      let txt = f.content
      let tn = txt.length()
      let mut dir_prefix = ""
      let mut last_sl = -1
      for j = 0; j < f.path.length(); j = j + 1 {
        if f.path[j] == '/'.to_int().to_uint16() { last_sl = j }
      }
      if last_sl >= 0 {
        dir_prefix = slice_str(f.path, 0, last_sl + 1)
      }
      let mut ci = 0
      while ci + 3 < tn && broken_links_count < 10 {
        if txt[ci] == ']'.to_int().to_uint16() && txt[ci + 1] == '('.to_int().to_uint16() {
          let mut cj = ci + 2
          while cj < tn && txt[cj] != ')'.to_int().to_uint16() && txt[cj] != '\n'.to_int().to_uint16() {
            cj = cj + 1
          }
          if cj < tn && txt[cj] == ')'.to_int().to_uint16() {
            let raw_t = slice_str(txt, ci + 2, cj)
            if raw_t.length() > 0 &&
               !match_at(raw_t, 0, "http://") &&
               !match_at(raw_t, 0, "https://") &&
               !match_at(raw_t, 0, "mailto:") &&
               !match_at(raw_t, 0, "#") {
              // Strip #anchor
              let mut hash_p = raw_t.length()
              for k = 0; k < raw_t.length(); k = k + 1 {
                if raw_t[k] == '#'.to_int().to_uint16() { hash_p = k; break }
              }
              let clean_t = slice_str(raw_t, 0, hash_p)
              if clean_t.length() > 0 && !match_at(clean_t, 0, "../") {
                let candidate = if match_at(clean_t, 0, "./") {
                  dir_prefix + slice_str(clean_t, 2, clean_t.length())
                } else {
                  dir_prefix + clean_t
                }
                if !all_paths.contains(candidate) && !all_paths.contains(clean_t) {
                  broken_links_count = broken_links_count + 1
                  findings.push({
                    id: "documentation.broken_link",
                    severity: "low",
                    dimension: "documentation",
                    title: "Broken relative link: " + clean_t,
                    path: f.path,
                    line: 1,
                    evidence: clean_t,
                  })
                }
              }
            }
          }
          ci = cj + 1
          continue
        }
        ci = ci + 1
      }
    }
  }

  // Detect 2-node and 3-node Python import cycles
  py_edges.each(fn(src_p, nbrs) {
    if cycle_count >= 5 { return }
    for i = 0; i < nbrs.length(); i = i + 1 {
      let mid = nbrs[i]
      if mid <= src_p { continue }
      match py_edges.get(mid) {
        Some(back) => {
          for j = 0; j < back.length(); j = j + 1 {
            if back[j] == src_p {
              cycle_count = cycle_count + 1
              findings.push({
                id: "architecture.import_cycle",
                severity: "medium",
                dimension: "maintainability",
                title: "Import cycle between " + src_p + " and " + mid,
                path: src_p,
                line: 1,
                evidence: src_p + " <-> " + mid,
              })
              break
            }
          }
        }
        None => ()
      }
    }
  })

  // Sort findings by severity (high > medium > low) then dimension priority
  fn sev_rank(s : String) -> Int {
    if s == "high" { 0 } else if s == "medium" { 1 } else { 2 }
  }
  fn dim_rank(d : String) -> Int {
    if d == "security" { 0 } else if d == "maintainability" { 1 } else if d == "tests" { 2 } else { 3 }
  }
  findings.sort_by(fn(a, b) {
    let sr = sev_rank(a.severity) - sev_rank(b.severity)
    if sr != 0 { sr } else {
      let dr = dim_rank(a.dimension) - dim_rank(b.dimension)
      if dr != 0 { dr } else { a.path.compare(b.path) }
    }
  })

  // Compute dimension scores (0-100) with smooth diminishing penalty curve
  fn damped_penalty(count : Int, first3 : Int, rest : Int, cap : Int) -> Int {
    let raw = if count <= 3 { count * first3 } else { 3 * first3 + (count - 3) * rest }
    if raw > cap { cap } else { raw }
  }

  let mut sec_score = 100 - secret_count * 25 - damped_penalty(dangerous_count, 6, 3, 25) - damped_penalty(debug_count, 5, 2, 15)
  if sec_score < 20 { sec_score = 20 }

  let maint_pen = damped_penalty(high_complexity_count, 5, 2, 26) +
                  damped_penalty(oversized_files, 5, 2, 24) +
                  damped_penalty(long_func_count, 3, 1, 12) +
                  damped_penalty(cycle_count, 8, 4, 20)
  let mut maint_score = 100 - maint_pen
  if maint_score < 35 { maint_score = 35 }

  // Build sorted language breakdown
  let langs : Array[(String, Int, Int)] = []
  lang_lines.each(fn(lname, llines) {
    let fc = match lang_counts.get(lname) { Some(v) => v; None => 0 }
    langs.push((lname, fc, llines))
  })
  langs.sort_by(fn(a, b) { b.2 - a.2 })

  let test_ratio = if source_files > 0 { (test_files * 100) / source_files } else { 100 }
  let mut test_score = if test_files == 0 && source_files > 0 { 35 }
    else if test_ratio >= 30 { 95 }
    else if test_ratio >= 15 { 82 }
    else { 68 }
  if has_ci { test_score = if test_score + 5 > 100 { 100 } else { test_score + 5 } }

  let mut doc_score = 50
  if has_readme { doc_score = doc_score + 30 }
  if has_license { doc_score = doc_score + 10 }
  if has_manifest { doc_score = doc_score + 10 }

  let overall = (sec_score * 30 + maint_score * 30 + test_score * 25 + doc_score * 15) / 100
  let band = band_for_score(overall)
  let grade = grade_for_score(overall)

  let sb = StringBuilder::new(size_hint=2048)
  sb.write_string("{\"schema_version\":2,\"engine\":\"moonbit-wasm\",\"project\":{\"name\":")
  write_json_str(sb, repo_name)
  sb.write_string("},\"scan\":{\"mode\":\"wasm\",\"files_total\":")
  sb.write_string(files.length().to_string())
  sb.write_string(",\"files_analyzed\":")
  sb.write_string(files.length().to_string())
  sb.write_string(",\"files_cached\":0,\"files_skipped\":0}")
  sb.write_string(",\"summary\":{\"overall_score\":")
  sb.write_string(overall.to_string())
  sb.write_string(",\"grade\":")
  write_json_str(sb, grade)
  sb.write_string(",\"band\":")
  write_json_str(sb, band)
  sb.write_string(",\"confidence\":\"high\",\"headline\":")
  write_json_str(sb, findings.length().to_string() + " finding(s); overall " + overall.to_string() + "/100 (" + band + ").")
  sb.write_string("},\"metrics\":{\"source_files\":")
  sb.write_string(source_files.to_string())
  sb.write_string(",\"test_files\":")
  sb.write_string(test_files.to_string())
  sb.write_string(",\"total_lines\":")
  sb.write_string(total_lines.to_string())
  sb.write_string(",\"todos\":")
  sb.write_string(total_todos.to_string())
  sb.write_string("},\"dimensions\":[")
  sb.write_string("{\"name\":\"Security\",\"score\":" + sec_score.to_string() + ",\"grade\":\"" + grade_for_score(sec_score) + "\"},")
  sb.write_string("{\"name\":\"Maintainability\",\"score\":" + maint_score.to_string() + ",\"grade\":\"" + grade_for_score(maint_score) + "\"},")
  sb.write_string("{\"name\":\"Tests & CI\",\"score\":" + test_score.to_string() + ",\"grade\":\"" + grade_for_score(test_score) + "\"},")
  sb.write_string("{\"name\":\"Documentation\",\"score\":" + doc_score.to_string() + ",\"grade\":\"" + grade_for_score(doc_score) + "\"}")
  sb.write_string("],\"languages\":[")
  let max_l = if langs.length() > 8 { 8 } else { langs.length() }
  for i = 0; i < max_l; i = i + 1 {
    if i > 0 { sb.write_char(',') }
    let (lname, fc, llines) = langs[i]
    let pct = if source_lines_total > 0 { (llines * 100) / source_lines_total } else { 0 }
    sb.write_string("{\"name\":")
    write_json_str(sb, lname)
    sb.write_string(",\"files\":" + fc.to_string() + ",\"lines\":" + llines.to_string() + ",\"pct\":" + pct.to_string() + "}")
  }
  sb.write_string("],\"actions\":[")
  let max_a = if findings.length() > 5 { 5 } else { findings.length() }
  for i = 0; i < max_a; i = i + 1 {
    if i > 0 { sb.write_char(',') }
    let f = findings[i]
    sb.write_string("{\"rank\":" + (i + 1).to_string() + ",\"severity\":")
    write_json_str(sb, f.severity)
    sb.write_string(",\"dimension\":")
    write_json_str(sb, f.dimension)
    sb.write_string(",\"title\":")
    write_json_str(sb, f.title)
    sb.write_string(",\"path\":")
    write_json_str(sb, f.path)
    sb.write_string(",\"line\":" + f.line.to_string() + ",\"evidence\":")
    write_json_str(sb, f.evidence)
    sb.write_char('}')
  }
  sb.write_string("],\"findings\":[")
  let max_f = if findings.length() > 50 { 50 } else { findings.length() }
  for i = 0; i < max_f; i = i + 1 {
    if i > 0 { sb.write_char(',') }
    let f = findings[i]
    sb.write_string("{\"id\":")
    write_json_str(sb, f.id)
    sb.write_string(",\"severity\":")
    write_json_str(sb, f.severity)
    sb.write_string(",\"dimension\":")
    write_json_str(sb, f.dimension)
    sb.write_string(",\"title\":")
    write_json_str(sb, f.title)
    sb.write_string(",\"path\":")
    write_json_str(sb, f.path)
    sb.write_string(",\"line\":")
    sb.write_string(f.line.to_string())
    sb.write_string(",\"evidence\":")
    write_json_str(sb, f.evidence)
    sb.write_char('}')
  }
  sb.write_string("]}")
  sb.to_string()
}
