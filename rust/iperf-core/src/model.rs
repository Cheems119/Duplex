use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::net::IpAddr;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Options {
    pub udp: bool,
    pub bidir: bool,
    pub parallel: u8,
    pub omit: u16,
    pub interval_ms: u32,
    pub bitrate: Option<u64>,
    pub family: u8,
    pub bind: Option<IpAddr>,
    pub local_port: Option<u16>,
    pub connect_ms: u32,
    pub length: Option<u32>,
    pub window: Option<u32>,
    pub mss: Option<u16>,
    pub no_delay: bool,
    pub dscp: Option<u8>,
    pub pacing_us: Option<u32>,
    pub udp_counters64: bool,
    pub repeating_payload: bool,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            udp: false,
            bidir: false,
            parallel: 1,
            omit: 0,
            interval_ms: 1000,
            bitrate: None,
            family: 0,
            bind: None,
            local_port: None,
            connect_ms: 5000,
            length: None,
            window: None,
            mss: None,
            no_delay: false,
            dscp: None,
            pacing_us: None,
            udp_counters64: false,
            repeating_payload: false,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Config {
    pub name: String,
    pub host: String,
    pub port: u16,
    pub reverse: bool,
    pub seconds: u32,
    #[serde(default)]
    pub options: Options,
}
impl Config {
    pub fn validate(&self) -> Result<(), String> {
        let h = &self.host;
        let valid = h.parse::<IpAddr>().is_ok()
            || (h.len() <= 253
                && h.bytes().any(|b| b.is_ascii_alphabetic())
                && h.split('.').all(|l| {
                    !l.is_empty()
                        && l.len() <= 63
                        && !l.starts_with('-')
                        && !l.ends_with('-')
                        && l.bytes().all(|b| b == b'-' || b.is_ascii_alphanumeric())
                }));
        if !valid || self.port == 0 || !(1..=60).contains(&self.seconds) || self.name.len() > 256 {
            return Err("config".into());
        }
        let o = &self.options;
        let streams = u32::from(o.parallel) * if o.bidir { 2 } else { 1 };
        let family = |address: IpAddr| if address.is_ipv4() { 4 } else { 6 };
        let host_family = h.parse::<IpAddr>().ok().map(family);
        let bind_family = o.bind.map(family);
        if !(1..=8).contains(&o.parallel)
            || o.omit > 30
            || !(500..=5000).contains(&o.interval_ms)
            || !(250..=30000).contains(&o.connect_ms)
            || !matches!(o.family, 0 | 4 | 6)
            || o.family != 0
                && [host_family, bind_family]
                    .into_iter()
                    .flatten()
                    .any(|f| f != o.family)
            || host_family.zip(bind_family).is_some_and(|(a, b)| a != b)
            || o.bidir && self.reverse
            || o.udp && (o.bitrate.is_none() || o.mss.is_some() || o.no_delay)
            || !o.udp && o.udp_counters64
            || o.bitrate.is_some_and(|b| {
                b < u64::from(o.parallel)
                    || b > if o.bidir {
                        5_000_000_000
                    } else {
                        10_000_000_000
                    }
            })
            || o.local_port
                .is_some_and(|p| p == 0 || u32::from(p) + streams - 1 > 65535)
            || o.length
                .is_some_and(|n| !(if o.udp { 16..=65507 } else { 1..=1048576 }).contains(&n))
            || o.window.is_some_and(|n| !(1..=536870912).contains(&n))
            || o.mss.is_some_and(|m| !(1..=32767).contains(&m))
            || o.dscp.is_some_and(|n| n > 63)
            || o.pacing_us
                .is_some_and(|n| o.bitrate.is_none() || !(100..=1000000).contains(&n))
        {
            return Err("config".into());
        }
        Ok(())
    }
    pub fn timeout(&self) -> u64 {
        u64::from(self.seconds)
            + u64::from(self.options.omit)
            + u64::from(self.options.connect_ms).div_ceil(1000)
            + 7
    }
    pub fn args(&self) -> Vec<String> {
        let o = &self.options;
        let mut a = vec![
            "-c".into(),
            self.host.clone(),
            "-p".into(),
            self.port.to_string(),
            "-t".into(),
            self.seconds.to_string(),
            "-i".into(),
            format!("{}.{:03}", o.interval_ms / 1000, o.interval_ms % 1000),
            "--connect-timeout".into(),
            o.connect_ms.to_string(),
            "--json-stream".into(),
            "--forceflush".into(),
        ];
        for (name, enabled) in [
            ("-R", self.reverse),
            ("--bidir", o.bidir),
            ("-u", o.udp),
            ("-4", o.family == 4),
            ("-6", o.family == 6),
            ("-N", o.no_delay),
            ("--udp-counters-64bit", o.udp_counters64),
            ("--repeating-payload", o.repeating_payload),
        ] {
            if enabled {
                a.push(name.into());
            }
        }
        for (name, value) in [
            ("-P", (o.parallel > 1).then(|| o.parallel.to_string())),
            ("-O", (o.omit > 0).then(|| o.omit.to_string())),
            (
                "-b",
                o.bitrate.map(|b| (b / u64::from(o.parallel)).to_string()),
            ),
            ("-B", o.bind.map(|ip| ip.to_string())),
            ("--cport", o.local_port.map(|p| p.to_string())),
            ("-l", o.length.map(|n| n.to_string())),
            ("-w", o.window.map(|n| n.to_string())),
            ("-M", o.mss.map(|n| n.to_string())),
            ("--dscp", o.dscp.map(|n| n.to_string())),
            ("--pacing-timer", o.pacing_us.map(|n| n.to_string())),
        ] {
            if let Some(value) = value {
                a.extend([name.into(), value]);
            }
        }
        a
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Stage {
    Starting,
    Running,
    Finishing,
    Cancelling,
    Completed,
    Cancelled,
    Failed,
    Interrupted,
}
impl Stage {
    pub fn active(self) -> bool {
        matches!(
            self,
            Self::Starting | Self::Running | Self::Finishing | Self::Cancelling
        )
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Sample {
    pub start: f64,
    pub end: f64,
    pub bps: f64,
    pub bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Snapshot {
    pub format: u8,
    pub id: String,
    pub time: u64,
    pub revision: u64,
    pub stage: Stage,
    pub config: Config,
    pub engine: String,
    #[serde(default)]
    pub cooperative: bool,
    #[serde(default)]
    pub responder: bool,
    #[serde(default, skip_deserializing)]
    pub ready: bool,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub note: String,
    #[serde(flatten)]
    pub flow: Flow,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub download: Option<Flow>,
    pub saved: bool,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Flow {
    pub samples: Vec<Sample>,
    pub sent: Option<f64>,
    pub received: Option<f64>,
    pub mean: Option<f64>,
    pub bytes: u64,
    pub incomplete: bool,
    pub retransmits: Option<u64>,
    pub jitter: Option<f64>,
    pub lost: Option<u64>,
    pub packets: Option<u64>,
}

impl Flow {
    fn record(&mut self, sum: &Value) -> Option<()> {
        if sum["omitted"] == true {
            return None;
        }
        let sample = Sample {
            start: sum["start"].as_f64()?,
            end: sum["end"].as_f64()?,
            bps: sum["bits_per_second"].as_f64()?,
            bytes: sum["bytes"].as_u64()?,
        };
        let last = self.samples.last().map_or(0., |s| s.end);
        if sample.start < last - 0.001
            || sample.end <= sample.start
            || sample.bps < 0.
            || self.samples.len() >= 128
        {
            return None;
        }
        self.incomplete |= sample.start > last + 0.01;
        self.bytes = self.bytes.checked_add(sample.bytes)?;
        self.samples.push(sample);
        let coverage: f64 = self.samples.iter().map(|p| p.end - p.start).sum();
        self.mean = Some(self.bytes as f64 * 8. / coverage);
        Some(())
    }

    fn summarize(&mut self, sent: &Value, received: &Value) {
        self.sent = sent["bits_per_second"].as_f64().filter(|b| *b >= 0.);
        self.received = received["bits_per_second"].as_f64().filter(|b| *b >= 0.);
        if let Some(bytes) = received["bytes"]
            .as_u64()
            .or_else(|| sent["bytes"].as_u64())
        {
            self.bytes = bytes;
        }
        self.retransmits = sent["retransmits"].as_u64();
        self.jitter = received["jitter_ms"].as_f64();
        self.lost = received["lost_packets"].as_u64();
        self.packets = received["packets"].as_u64();
    }

    fn has_summary(&self) -> bool {
        self.received.is_some() || self.sent.is_some()
    }

    fn clear_summary(&mut self) {
        self.received = None;
        self.sent = None;
        self.retransmits = None;
        self.jitter = None;
        self.lost = None;
        self.packets = None;
        self.bytes = self.samples.iter().map(|s| s.bytes).sum();
    }
}

impl Snapshot {
    pub fn new(config: Config, time: u64, id: String) -> Self {
        let download = config.options.bidir.then(Flow::default);
        Self {
            format: 1,
            id,
            time,
            revision: 1,
            stage: Stage::Starting,
            config,
            engine: "iperf 3.21".into(),
            cooperative: false,
            responder: false,
            ready: false,
            note: String::new(),
            flow: Flow::default(),
            download,
            saved: true,
            error: None,
        }
    }
    pub fn event(&mut self, line: &str) -> Option<()> {
        if self.responder && line.trim() == "LISTENING" {
            self.ready = true;
            return Some(());
        }
        let v: Value = serde_json::from_str(line).ok()?;
        let d = &v["data"];
        // iperf reports the client's forward stream first on both endpoints.
        let swap = self.responder && self.config.options.bidir;
        match v["event"].as_str()? {
            "start" => {
                self.stage = Stage::Running;
            }
            "interval" => {
                let (first, second) = if swap {
                    ("sum_bidir_reverse", "sum")
                } else {
                    ("sum", "sum_bidir_reverse")
                };
                let recorded = self.flow.record(&d[first]).is_some();
                let downloaded = self
                    .download
                    .as_mut()
                    .and_then(|flow| flow.record(&d[second]))
                    .is_some();
                if !recorded && !downloaded {
                    return None;
                }
                self.stage = Stage::Running;
            }
            "error" => {
                self.error = Some(classify(d.as_str()?).into());
                self.stage = Stage::Finishing;
            }
            "end" => {
                // Server JSON includes placeholders for the remote endpoint.
                // A zero in that slot is not a measurement.
                let (sent, received) = if swap {
                    (
                        &d["sum_sent_bidir_reverse"],
                        &d["sum_received_bidir_reverse"],
                    )
                } else {
                    (&d["sum_sent"], &d["sum_received"])
                };
                if !self.responder {
                    self.flow.summarize(sent, received);
                } else if self.config.reverse {
                    self.flow.summarize(&Value::Null, received);
                } else {
                    self.flow.summarize(sent, &Value::Null);
                }
                if let Some(download) = &mut self.download {
                    if swap {
                        download.summarize(&Value::Null, &d["sum_received"]);
                    } else {
                        download.summarize(
                            &d["sum_sent_bidir_reverse"],
                            &d["sum_received_bidir_reverse"],
                        );
                    }
                }
                self.stage = Stage::Finishing;
            }
            _ => return None,
        }
        Some(())
    }

    pub fn finish(&mut self, exit: Result<(), &str>) {
        if !self.stage.active() {
            return;
        }
        self.stage = if exit == Err("cleanup") {
            self.error = Some("cleanup".into());
            Stage::Failed
        } else if self.stage == Stage::Cancelling {
            self.error = None;
            Stage::Cancelled
        } else if exit.is_ok()
            && self.error.is_none()
            && self.flow.has_summary()
            && self.download.as_ref().is_none_or(Flow::has_summary)
        {
            Stage::Completed
        } else {
            self.error
                .get_or_insert(exit.err().unwrap_or("incomplete").into());
            Stage::Failed
        };
        if self.stage != Stage::Completed {
            self.flow.clear_summary();
            if let Some(download) = &mut self.download {
                download.clear_summary();
            }
        }
        self.revision += 1;
    }
}
fn classify(message: &str) -> &'static str {
    let m = message.to_lowercase();
    if m.contains("busy") {
        "busy"
    } else if m.contains("refused") {
        "refused"
    } else if m.contains("timed out") || m.contains("timeout") {
        "timeout"
    } else if m.contains("unreachable") || m.contains("resolve") || m.contains("no route") {
        "network"
    } else {
        "incomplete"
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn session() -> Snapshot {
        Snapshot::new(
            Config {
                name: "test".into(),
                host: "::1".into(),
                reverse: false,
                port: 5201,
                seconds: 10,
                options: Options::default(),
            },
            1,
            "1".into(),
        )
    }
    #[test]
    fn invitation_observes_local_streams_and_ignores_placeholders() {
        let mut s = session();
        s.cooperative = true;
        s.responder = true;
        s.config.options.bidir = true;
        s.download = Some(Flow::default());
        s.event("LISTENING\r\n").unwrap();
        assert!(s.ready && s.stage == Stage::Starting);
        s.event(r#"{"event":"interval","data":{"sum":{"start":0,"end":1,"bytes":20,"bits_per_second":160},"sum_bidir_reverse":{"start":0,"end":1,"bytes":30,"bits_per_second":240}}}"#).unwrap();
        s.event(r#"{"event":"end","data":{"sum_received":{"bytes":20,"bits_per_second":160},"sum_sent":{"bytes":0,"bits_per_second":0},"sum_sent_bidir_reverse":{"bytes":30,"bits_per_second":240},"sum_received_bidir_reverse":{"bytes":0,"bits_per_second":0}}}"#).unwrap();
        s.finish(Ok(()));
        assert_eq!(s.stage, Stage::Completed);
        assert_eq!(s.flow.samples[0].bps, 240.);
        assert_eq!(
            (s.flow.sent, s.flow.received, s.flow.bytes),
            (Some(240.), None, 30)
        );
        let download = s.download.unwrap();
        assert_eq!(download.samples[0].bps, 160.);
        assert_eq!(
            (download.sent, download.received, download.bytes),
            (None, Some(160.), 20)
        );
    }
    #[test]
    fn fixtures() {
        for (raw, rate) in [
            (
                include_str!("../../../fixtures/upload.jsonl"),
                34437537807.8001,
            ),
            (
                include_str!("../../../fixtures/download.jsonl"),
                31943117896.367935,
            ),
        ] {
            let mut s = session();
            for line in raw.lines() {
                s.event(line).unwrap();
            }
            s.finish(Ok(()));
            assert_eq!(s.stage, Stage::Completed);
            assert!((s.flow.received.unwrap() - rate).abs() < 0.001);
            assert_eq!(s.flow.samples.len(), 10);
            assert!(!s.flow.incomplete);
            assert!(
                (s.flow.mean.unwrap()
                    - s.flow.samples.iter().map(|p| p.bytes).sum::<u64>() as f64 * 8.
                        / s.flow.samples.last().unwrap().end)
                    .abs()
                    < 1.
            );
        }
    }
    #[test]
    fn timeout() {
        let mut s = session();
        for l in include_str!("../../../fixtures/timeout.jsonl").lines() {
            s.event(l);
        }
        s.finish(Ok(()));
        assert_eq!(s.stage, Stage::Failed);
        assert_eq!(s.error.unwrap(), "timeout");
    }
    #[test]
    fn gaps_and_zero() {
        let mut s = session();
        for (start, end, bytes) in [(0, 1, 100), (2, 4, 0)] {
            let v = serde_json::json!({"event":"interval","data":{"sum":{"start":start,"end":end,"bytes":bytes,"bits_per_second":bytes*8}}});
            s.event(&v.to_string()).unwrap();
        }
        assert_eq!(s.flow.mean, Some(800. / 3.));
        assert!(s.flow.incomplete);
        assert_eq!(s.flow.samples.last().unwrap().bps, 0.);
        s.stage = Stage::Cancelling;
        s.finish(Ok(()));
        s.finish(Err("cleanup"));
        assert_eq!(s.stage, Stage::Cancelled);
        assert_eq!(s.flow.bytes, 100);
    }
    #[test]
    fn udp_contract() {
        let mut c = session().config;
        c.options = Options {
            udp: true,
            bidir: true,
            parallel: 4,
            bitrate: Some(100_000_003),
            ..Options::default()
        };
        assert!(c.validate().is_ok());
        assert!(c.args().windows(2).any(|pair| pair == ["-b", "25000000"]));
        assert!(c.args().windows(2).any(|pair| pair == ["-P", "4"]));
        assert!(c.args().contains(&"--bidir".into()));
        for invalid in [None, Some(3), Some(5_000_000_001)] {
            c.options.bitrate = invalid;
            assert!(c.validate().is_err());
        }
    }
    #[test]
    fn bidirectional_samples_and_results() {
        let mut s = session();
        s.download = Some(Flow::default());
        let interval = r#"{"event":"interval","data":{"sum":{"start":0,"end":0.5,"bytes":11,"bits_per_second":176,"omitted":true},"sum_bidir_reverse":{"start":0,"end":0.5,"bytes":23,"bits_per_second":368,"omitted":true}}}"#;
        assert!(s.event(interval).is_none());
        s.event(&interval.replace("true", "false")).unwrap();
        s.event(r#"{"event":"end","data":{"sum_sent":{"bits_per_second":176},"sum_received":{"bits_per_second":160,"bytes":10,"jitter_ms":0.2,"lost_packets":1,"packets":11},"sum_sent_bidir_reverse":{"bits_per_second":368},"sum_received_bidir_reverse":{"bits_per_second":300,"bytes":20,"jitter_ms":0.8,"lost_packets":3,"packets":23}}}"#).unwrap();
        s.finish(Ok(()));
        assert_eq!(s.stage, Stage::Completed);
        assert_eq!(s.flow.mean, Some(176.));
        assert_eq!(s.flow.received, Some(160.));
        assert_eq!(s.flow.lost, Some(1));
        let download = s.download.unwrap();
        assert_eq!(download.mean, Some(368.));
        assert_eq!(download.received, Some(300.));
        assert_eq!(download.bytes, 20);
        assert_eq!(download.jitter, Some(0.8));
    }
    #[test]
    fn legacy_config_and_history() {
        let config = r#"{"name":"old","host":"127.0.0.1","port":5201,"seconds":10,"reverse":true}"#;
        let snap = format!(
            r#"{{"format":1,"id":"1","time":1,"revision":1,"config":{config},"engine":"iperf 3.21","stage":"completed","received":123.0,"saved":true,"error":null}}"#
        );
        let snapshot: Snapshot = serde_json::from_str(&snap).unwrap();
        assert_eq!(snapshot.flow.received, Some(123.0));
        assert!(snapshot.download.is_none());
        assert_eq!(snapshot.config.options.parallel, 1);
        assert!(snapshot.config.validate().is_ok());
    }
    #[test]
    fn validate() {
        let mut c = session().config;
        assert!(c.validate().is_ok());
        c.reverse = true;
        assert_eq!(c.args().last().unwrap(), "-R");
        for host in ["-s", "127.0.0.1 -D", "a;dir", "999.1.1.1"] {
            c.host = host.into();
            assert!(c.validate().is_err())
        }
    }
}
