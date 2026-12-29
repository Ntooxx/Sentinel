///| JSON serialization and single-file analysis entry point.

pub fn write_json_str(sb : StringBuilder, s : String) -> Unit {
  sb.write_char('"')
  let n = s.length()
  for i = 0; i < n; i = i + 1 {
    let c = s[i]
    if c == '"'.to_int().to_uint16() {
      sb.write_string("\\\"")
    } else if c == '\\'.to_int().to_uint16() {
      sb.write_string("\\\\")
    } else if c == '\n'.to_int().to_uint16() {
      sb.write_string("\\n")
    } else if c == '\r'.to_int().to_uint16() {
      sb.write_string("\\r")
    } else if c == '\t'.to_int().to_uint16() {
      sb.write_string("\\t")
    } else if c < 32 {
      sb.write_string("\\u00")
      sb.write_char(hex_nibble((c.to_uint() >> 4) & 0xfU))
      sb.write_char(hex_nibble(c.to_uint() & 0xfU))
    } else {
      sb.write_char(c.to_int().unsafe_to_char())
    }
  }
  sb.write_char('"')
}

///| Check if the first `probe_len` bytes contain a NUL byte.
pub fn is_binary_bytes(data : Bytes, probe_len : Int) -> Bool {
  let limit = if data.length() < probe_len { data.length() } else { probe_len }
  for i = 0; i < limit; i = i + 1 {
    if data[i] == b'\x00' {
      return true
    }
  }
  false
}

///| Decode UTF-8 bytes into a MoonBit String (replacing invalid bytes with U+FFFD).
pub fn decode_utf8(data : Bytes) -> (String, Bool) {
  let n = data.length()
  let sb = StringBuilder::new(size_hint=n)
  let mut replaced = false
  let mut i = 0
  while i < n {
    let b0 = data[i].to_int()
    if b0 < 0x80 {
      sb.write_char(b0.unsafe_to_char())
      i = i + 1
    } else if (b0 & 0xE0) == 0xC0 && i + 1 < n {
      let b1 = data[i + 1].to_int()
      if (b1 & 0xC0) == 0x80 {
        let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
        sb.write_char(cp.unsafe_to_char())
        i = i + 2
      } else {
        sb.write_char('\u{FFFD}')
        replaced = true
        i = i + 1
      }
    } else if (b0 & 0xF0) == 0xE0 && i + 2 < n {
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      if (b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80 {
        let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
        sb.write_char(cp.unsafe_to_char())
        i = i + 3
      } else {
        sb.write_char('\u{FFFD}')
        replaced = true
        i = i + 1
      }
    } else if (b0 & 0xF8) == 0xF0 && i + 3 < n {
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      let b3 = data[i + 3].to_int()
      if (b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80 && (b3 & 0xC0) == 0x80 {
        let cp = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
        sb.write_char(cp.unsafe_to_char())
        i = i + 4
      } else {
        sb.write_char('\u{FFFD}')
        replaced = true
        i = i + 1
      }
    } else {
      sb.write_char('\u{FFFD}')
      replaced = true
      i = i + 1
    }
  }
  (sb.to_string(), replaced)
}

///| Analyze one file's raw bytes and return a compact JSON object matching FileAnalysis.
pub fn analyze_file_json(
  rel_path : String,
  language : String,
  role : String,
  size : Int,
  mtime_ns : String,
  data : Bytes,
  is_source : Bool,
  is_test : Bool,
  is_config : Bool,
  is_manifest : Bool,
) -> String {
  if is_binary_bytes(data, 8192) {
    let sb = StringBuilder::new(size_hint=128)
    sb.write_string("{\"path\":")
    write_json_str(sb, rel_path)
    sb.write_string(",\"error\":\"binary\"}")
    return sb.to_string()
  }

  let (full_text, replaced) = decode_utf8(data)
  let full_limit = 1048576
  let sampled = data.length() > full_limit
  let text = if sampled { slice_str(full_text, 0, full_limit) } else { full_text }
  let hash = sha256_hex(data)
  let lines = count_lines(full_text)
  let todos = count_todos(text)

  let mut symbols : Array[SymbolFact] = []
  let mut imports : Array[ImportFact] = []
  if language == "python" && not(sampled) {
    let py = analyze_python(rel_path, text)
    if py.needs_fallback {
      let sb = StringBuilder::new(size_hint=96)
      sb.write_string("{\"path\":")
      write_json_str(sb, rel_path)
      sb.write_string(",\"fallback\":true}")
      return sb.to_string()
    }
    symbols = py.symbols
    imports = py.imports
  }

  let mut secrets : Array[SecretHit] = []
  let mut dangerous : Array[PatternHit] = []
  let mut debug_hits : Array[PatternHit] = []
  if is_source || is_config || is_manifest {
    secrets = find_secrets(text, 5)
  }
  if is_source && not(is_test) {
    dangerous = find_dangerous_patterns(text, 10)
    debug_hits = find_debug_patterns(text, 5)
  }

  let sb = StringBuilder::new(size_hint=512)
  sb.write_string("{\"path\":")
  write_json_str(sb, rel_path)
  sb.write_string(",\"language\":")
  write_json_str(sb, language)
  sb.write_string(",\"role\":")
  write_json_str(sb, role)
  sb.write_string(",\"size\":")
  sb.write_string(size.to_string())
  sb.write_string(",\"lines\":")
  sb.write_string(lines.to_string())
  sb.write_string(",\"mtime_ns\":")
  sb.write_string(mtime_ns)
  sb.write_string(",\"content_hash\":")
  write_json_str(sb, hash)
  sb.write_string(",\"encoding_replaced\":")
  sb.write_string(if replaced { "true" } else { "false" })
  sb.write_string(",\"todos\":")
  sb.write_string(todos.to_string())
  sb.write_string(",\"sampled\":")
  sb.write_string(if sampled { "true" } else { "false" })

  sb.write_string(",\"symbols\":[")
  for i = 0; i < symbols.length(); i = i + 1 {
    if i > 0 { sb.write_char(',') }
    let s = symbols[i]
    sb.write_string("{\"name\":")
    write_json_str(sb, s.name)
    sb.write_string(",\"qualname\":")
    write_json_str(sb, s.qualname)
    sb.write_string(",\"kind\":")
    write_json_str(sb, s.kind)
    sb.write_string(",\"line\":")
    sb.write_string(s.line.to_string())
    sb.write_string(",\"end_line\":")
    sb.write_string(s.end_line.to_string())
    sb.write_string(",\"complexity\":")
    sb.write_string(s.complexity.to_string())
    sb.write_string(",\"length\":")
    sb.write_string(s.length.to_string())
    sb.write_char('}')
  }
  sb.write_char(']')

  sb.write_string(",\"imports\":[")
  for i = 0; i < imports.length(); i = i + 1 {
    if i > 0 { sb.write_char(',') }
    let imp = imports[i]
    sb.write_char('[')
    write_json_str(sb, imp.target)
    sb.write_char(',')
    write_json_str(sb, imp.kind)
    sb.write_char(']')
  }
  sb.write_char(']')

  sb.write_string(",\"meta\":{")
  let mut has_meta = false
  if sampled {
    sb.write_string("\"sampled\":true")
    has_meta = true
  }
  if secrets.length() > 0 {
    if has_meta { sb.write_char(',') }
    sb.write_string("\"secrets\":[")
    for i = 0; i < secrets.length(); i = i + 1 {
      if i > 0 { sb.write_char(',') }
      let h = secrets[i]
      sb.write_string("{\"line\":")
      sb.write_string(h.line.to_string())
      sb.write_string(",\"kind\":")
      write_json_str(sb, h.kind)
      sb.write_string(",\"redacted\":")
      write_json_str(sb, h.redacted)
      sb.write_char('}')
    }
    sb.write_char(']')
    has_meta = true
  }
  if dangerous.length() > 0 {
    if has_meta { sb.write_char(',') }
    sb.write_string("\"dangerous\":[")
    for i = 0; i < dangerous.length(); i = i + 1 {
      if i > 0 { sb.write_char(',') }
      let h = dangerous[i]
      sb.write_string("{\"line\":")
      sb.write_string(h.line.to_string())
      sb.write_string(",\"kind\":")
      write_json_str(sb, h.kind)
      sb.write_char('}')
    }
    sb.write_char(']')
    has_meta = true
  }
  if debug_hits.length() > 0 {
    if has_meta { sb.write_char(',') }
    sb.write_string("\"debug\":[")
    for i = 0; i < debug_hits.length(); i = i + 1 {
      if i > 0 { sb.write_char(',') }
      let h = debug_hits[i]
      sb.write_string("{\"line\":")
      sb.write_string(h.line.to_string())
      sb.write_string(",\"kind\":")
      write_json_str(sb, h.kind)
      sb.write_char('}')
    }
    sb.write_char(']')
  }
  sb.write_string("}}")
  sb.to_string()
}
