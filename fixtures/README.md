# Windows 回环样本

2026-12-21，Windows x64，WinGet ar51an.iPerf3 3.21，Cygwin 3.6.7。服务端仅绑定 127.0.0.1:45291。cookie 与主机标识已移除。回环数值只用于重放和解析验证，不能用来推断局域网性能。

- upload.jsonl 来自 iperf3 -c 127.0.0.1 -p 45291 -t 10 -i 1 --json-stream --forceflush，接收端 34437537807.8001 bit/s。
- download.jsonl 额外指定 -R，接收端 31943117896.367935 bit/s。
- timeout.jsonl 在服务端退出后采集，错误之后还有空 end，必须保持失败。

取消样板只截取真实运行区间并注入取消事件。文件不作为 Flutter 生产资源。
