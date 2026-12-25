use super::model::{Snapshot, Stage};
use serde_json::value::{to_raw_value, RawValue};
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
};

const MAX_BYTES: u64 = 5 * 1024 * 1024;

pub fn write(path: &Path, data: &[u8]) -> io::Result<()> {
    let tmp = path.with_extension("tmp");
    let mut file = fs::File::create(&tmp)?;
    file.write_all(data)?;
    file.sync_all()?;
    drop(file);
    fs::rename(tmp, path)
}
pub fn path(dir: &Path, id: &str) -> Result<PathBuf, String> {
    if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit() || b == b'-') {
        return Err("id".into());
    }
    Ok(dir.join(format!("{id}.json")))
}
pub fn files(dir: &Path) -> io::Result<Vec<PathBuf>> {
    let mut paths: Vec<_> = fs::read_dir(dir)?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "json"))
        .collect();
    paths.sort_unstable_by(|a, b| b.cmp(a));
    Ok(paths)
}
pub fn store(dir: &Path, s: &Snapshot) -> io::Result<()> {
    let path = dir.join(format!("{}.json", s.id));
    write(&path, &serde_json::to_vec(s)?)?;
    let _ = fs::remove_file(dir.join(format!("{}.running", s.id)));
    let mut bytes = 0;
    for (i, p) in files(dir)?.iter().enumerate() {
        bytes += p.metadata()?.len();
        if i >= 100 || bytes > MAX_BYTES {
            fs::remove_file(p)?;
        }
    }
    Ok(())
}

// Edit only the note. Preserve sample precision and even fields written by a
// newer version. Editing must never evict older measurements to make room.
pub fn set_note(dir: &Path, id: &str, note: &str) -> Result<(), String> {
    let file = path(dir, id)?;
    let note = note.trim();
    if note.len() > 8192 {
        return Err("note".into());
    }
    let update = || -> io::Result<()> {
        let mut fields: BTreeMap<String, Box<RawValue>> =
            serde_json::from_slice(&fs::read(&file)?)?;
        if fields
            .get("id")
            .and_then(|v| serde_json::from_str::<String>(v.get()).ok())
            .as_deref()
            != Some(id)
        {
            return Err(io::ErrorKind::InvalidData.into());
        }
        if note.is_empty() {
            fields.remove("note");
        } else {
            fields.insert("note".into(), to_raw_value(note)?);
        }
        let bytes = serde_json::to_vec(&fields)?;
        let mut total = bytes.len() as u64;
        for other in files(dir)? {
            if other != file {
                total += other.metadata()?.len();
            }
        }
        if total > MAX_BYTES {
            return Err(io::Error::other("history full"));
        }
        write(&file, &bytes)
    };
    update().map_err(super::io_error)
}
pub fn recover(dir: &Path) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    for entry in fs::read_dir(dir)? {
        let p = entry?.path();
        if p.extension().is_none_or(|ext| ext != "running") {
            continue;
        }
        if p.with_extension("json").exists() {
            fs::remove_file(p)?;
            continue;
        }
        if let Ok(mut s) = serde_json::from_slice::<Snapshot>(&fs::read(&p)?) {
            if p.file_stem().and_then(|v| v.to_str()) != Some(&s.id) {
                continue;
            }
            s.stage = Stage::Interrupted;
            s.revision += 1;
            store(dir, &s)?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Config;
    #[test]
    fn notes_preserve_measurements_and_never_recreate_or_evict_results() {
        let dir = std::env::temp_dir().join(format!("iperf-notes-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let path = dir.join("42.json");
        let raw = r#"{"id":"42","future":true,"samples":[{"bps":3.14159265358979323}]}"#;
        fs::write(&path, raw).unwrap();
        set_note(&dir, "42", "  客厅 · 5GHz  ").unwrap();
        let read = || fs::read_to_string(&path).unwrap();
        assert!(read().contains(r#""note":"客厅 · 5GHz""#));
        assert!(read().contains("3.14159265358979323"));
        assert!(read().contains(r#""future":true"#));
        set_note(&dir, "42", "  ").unwrap();
        assert!(!read().contains("note"));
        let previous = read();
        fs::write(
            dir.join("41.json"),
            vec![0; MAX_BYTES as usize - previous.len()],
        )
        .unwrap();
        assert!(set_note(&dir, "42", "full").is_err());
        assert_eq!(read(), previous);
        assert_eq!(files(&dir).unwrap().len(), 2);
        assert!(set_note(&dir, "../42", "x").is_err());
        fs::remove_file(path).unwrap();
        assert!(set_note(&dir, "42", "gone").is_err());
        assert!(!dir.join("42.json").exists());
        fs::remove_file(dir.join("41.json")).unwrap();
        fs::remove_dir(dir).unwrap();
    }

    #[test]
    fn recovery_and_limits() {
        let dir = std::env::temp_dir().join(format!(
            "iperf-storage-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir(&dir).unwrap();
        let mut s = Snapshot::new(
            Config {
                host: "localhost".into(),
                name: "local".into(),
                seconds: 10,
                reverse: false,
                port: 5201,
                options: Default::default(),
            },
            0,
            "100".into(),
        );
        let marker = dir.join("100.running");
        let data = serde_json::to_vec(&s).unwrap();
        write(&marker, &data).unwrap();
        recover(&dir).unwrap();
        let read = || {
            serde_json::from_slice::<Snapshot>(&fs::read(dir.join("100.json")).unwrap()).unwrap()
        };
        assert_eq!(read().stage, Stage::Interrupted);
        assert!(read().note.is_empty());
        set_note(&dir, "100", "Office").unwrap();
        assert_eq!(read().note, "Office");
        s.stage = Stage::Cancelled;
        store(&dir, &s).unwrap();
        write(&marker, &data).unwrap();
        recover(&dir).unwrap();
        assert_eq!(read().stage, Stage::Cancelled);
        assert!(!marker.exists());
        for i in 101..=200 {
            s.id = i.to_string();
            store(&dir, &s).unwrap();
        }
        assert_eq!(files(&dir).unwrap().len(), 100);
        assert!(!dir.join("100.json").exists());
        fs::write(dir.join("201.json"), vec![0u8; 5 * 1024 * 1024]).unwrap();
        s.id = "202".into();
        store(&dir, &s).unwrap();
        assert_eq!(files(&dir).unwrap(), [dir.join("202.json")]);
        assert!(path(&dir, "../abc").is_err());
        fs::remove_file(dir.join("202.json")).unwrap();
        fs::remove_dir(dir).unwrap();
    }
}
