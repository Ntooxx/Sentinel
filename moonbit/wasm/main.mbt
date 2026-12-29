///| Minimal linear-memory WASM bridge for browser JS (zero dependencies).
///  JS writes UTF-8 payload bytes via alloc_buf + write_byte,
///  calls run_analyze(), then reads UTF-8 JSON bytes via result_len + result_byte.

let in_buf : Ref[FixedArray[Byte]] = Ref::new(FixedArray::make(0, b'\x00'))
let out_buf : Ref[Bytes] = Ref::new(Bytes::new(0))

pub fn alloc_buf(n : Int) -> Unit {
  in_buf.val = FixedArray::make(n, b'\x00')
}

pub fn write_byte(idx : Int, b : Int) -> Unit {
  in_buf.val[idx] = (b & 0xff).to_byte()
}

fn str_to_utf8(s : String) -> Bytes {
  let n = s.length()
  let arr : Array[Byte] = []
  for i = 0; i < n; i = i + 1 {
    let cp = s[i].to_int()
    if cp < 0x80 {
      arr.push(cp.to_byte())
    } else if cp < 0x800 {
      arr.push((0xC0 | (cp >> 6)).to_byte())
      arr.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      arr.push((0xE0 | (cp >> 12)).to_byte())
      arr.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      arr.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  Bytes::from_array(arr)
}

pub fn run_analyze() -> Int {
  let raw = Bytes::from_array(in_buf.val)
  let (payload, _) = @core.decode_utf8(raw)
  let json = @core.analyze_repo_wasm(payload)
  let encoded = str_to_utf8(json)
  out_buf.val = encoded
  encoded.length()
}

pub fn result_len() -> Int {
  out_buf.val.length()
}

pub fn result_byte(idx : Int) -> Int {
  out_buf.val[idx].to_int()
}
