# Apply only to the pinned, freshly extracted iperf 3.21 sources.
# The GUI supplies these variables to a single child, never to manual tests.
param([Parameter(Mandatory)][string]$Source, [switch]$Android)
$ErrorActionPreference = 'Stop'
function Edit-IperfSource([string]$file, [string]$needle, [string]$replacement) {
    $path = Join-Path $Source $file
    $text = [IO.File]::ReadAllText($path)
    if ($text.IndexOf($needle) -lt 0 -or $text.IndexOf($needle) -ne $text.LastIndexOf($needle)) {
        throw "Unexpected patch location in $file for $needle"
    }
    [IO.File]::WriteAllText($path, $text.Replace($needle, $replacement))
}

$ready = 'iperf_time_now(&last_receive_time); // Initialize last time something was received'
$marker = '{ puts("LISTENING"); fflush(stdout); } '
if (!$Android) { $marker = 'if (getenv("IPERF_GUI_PEER")) ' + $marker }
Edit-IperfSource iperf_server_api.c $ready ($marker + $ready)
Edit-IperfSource iperf_client_api.c 'make_cookie(test->cookie);' @'
const char *session = getenv("IPERF_GUI_COOKIE");
    if (session && strlen(session) == COOKIE_SIZE - 1)
        memcpy(test->cookie, session, COOKIE_SIZE);
    else
        make_cookie(test->cookie);
'@

# Restrict the control socket and the individual data streams to the
# inviting address. Windows UDP already checks against the control socket.
function Get-PeerCheck([string]$address) {
    return "(getenv(""IPERF_GUI_PEER"") && ($address.ss_family != AF_INET || ((struct sockaddr_in *)&$address)->sin_addr.s_addr != inet_addr(getenv(""IPERF_GUI_PEER""))))"
}
$check = Get-PeerCheck 'addr'
Edit-IperfSource iperf_server_api.c 'FD_SET(test->ctrl_sck, &test->read_set);' @"
const char *session = getenv("IPERF_GUI_COOKIE");
        if ($check || (session && (strlen(session) != COOKIE_SIZE - 1 ||
                memcmp(test->cookie, session, COOKIE_SIZE) != 0))) {
            i_errno = IERECVCOOKIE;
            goto error_handling;
        }
        FD_SET(test->ctrl_sck, &test->read_set);
"@
$tcp = 'strncmp(test->cookie, cookie, COOKIE_SIZE) != 0'
Edit-IperfSource iperf_tcp.c $tcp ("$check || " + $tcp)
if ($Android) {
    $udp = 'connect(s, (struct sockaddr *) &sa_peer, len) < 0'
    Edit-IperfSource iperf_udp.c $udp ((Get-PeerCheck 'sa_peer') + ' || ' + $udp)
}

# Enforce the approved traffic envelope before creating any streams.
Edit-IperfSource iperf_api.c 'if ((s = test->protocol->listen(test)) < 0) {' @'
const char *approved = getenv("IPERF_GUI_PARAMS");
        if (approved) {
            char actual[128];
            snprintf(actual, sizeof(actual), "%d/%d/%d/%d/%d/%d/%llu",
                     test->protocol->id == Pudp, !!test->reverse, !!test->bidirectional,
                     test->duration, test->omit, test->num_streams,
                     (unsigned long long)test->settings->rate);
            if (strcmp(approved, actual) || test->settings->bytes || test->settings->blocks ||
                (test->protocol->id != Ptcp && test->protocol->id != Pudp) ||
                test->server_affinity != -1) {
                i_errno = IERECVPARAMS;
                return -1;
            }
        }
        if ((s = test->protocol->listen(test)) < 0) {
'@
