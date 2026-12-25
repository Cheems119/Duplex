use crate::frb_generated::StreamSink;

pub fn initialize(directory: String) -> Result<String, String> {
    iperf_core::initialize(directory)
}
pub fn watch(sink: StreamSink<String>) {
    iperf_core::watch(move |json| sink.add(json).is_ok());
}
pub fn start(config: String) -> Result<String, String> {
    iperf_core::start(&config)
}
pub fn start_cooperative(config: String, key: String, serve: bool) -> Result<String, String> {
    iperf_core::start_cooperative(&config, key, serve)
}
pub fn cancel(id: String) {
    iperf_core::cancel(&id)
}
pub fn list_history(offset: u32) -> Result<String, String> {
    iperf_core::list_history(offset as usize)
}
pub fn result(id: String) -> Result<String, String> {
    iperf_core::result(&id)
}
pub fn set_history_note(id: String, note: String) -> Result<(), String> {
    iperf_core::set_history_note(&id, &note)
}
pub fn delete_result(id: String) -> Result<(), String> {
    iperf_core::delete_result(&id)
}
pub fn retry_save(id: String) -> Result<(), String> {
    iperf_core::retry_save(&id)
}
pub fn save_preferences(data: String) -> Result<(), String> {
    iperf_core::save_preferences(&data)
}
pub fn start_server(host: String, port: u16) -> Result<(), String> {
    iperf_core::start_server(host, port)
}
pub fn stop_server() {
    iperf_core::stop_server()
}
pub fn watch_server(sink: StreamSink<String>) {
    iperf_core::watch_server(move |msg| sink.add(msg).is_ok());
}
