use std::fs::OpenOptions;
use std::io::Write;
use std::path::Path;

pub fn append_hr_sample(path: String, unix_ms: i64, bpm: i32, source: String) -> Result<(), String> {
    let file_path = Path::new(&path);
    let is_new = !file_path.exists();
    let mut file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(file_path)
        .map_err(|e| e.to_string())?;
    if is_new {
        file.write_all(b"timestamp_ms,bpm,source\n")
            .map_err(|e| e.to_string())?;
    }
    let line = format!("{},{},{}\n", unix_ms, bpm, source);
    file.write_all(line.as_bytes())
        .map_err(|e| e.to_string())?;
    Ok(())
}
