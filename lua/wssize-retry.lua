local budgets, budget_count = {}, 0
local reset_limit, reset_period, destination_limit = 8, 10, 256

local function allow_reset(desync)
    local dis, now = desync.dis, os.time()
    local dst = dis.ip and dis.ip.ip_dst or dis.ip6 and dis.ip6.ip6_dst
    local hostname = desync.track.hostname

    if not dst or type(hostname) ~= "string" or hostname == "" then return false end
    for key, entry in pairs(budgets) do
        if now < entry.start or now - entry.start >= reset_period then
            budgets[key], budget_count = nil, budget_count - 1
        end
    end

    local key = tostring(#dst) .. ":" .. dst .. tostring(dis.tcp.th_dport)
    local entry = budgets[key]

    if not entry then
        if budget_count >= destination_limit then return false end
        entry = {start = now, count = 0}
        budgets[key], budget_count = entry, budget_count + 1
    end

    if entry.count >= reset_limit then return false end
    entry.count = entry.count + 1
    return true
end

function wssize_first_retry(ctx, desync)
    local dis, track = desync.dis, desync.track
    local tcp = dis.tcp

    if not ctx or not b_ipcache_hostname or not tcp or not track or
       not track.lua_state or dis.frag or dis.frag_off then return end

    if not desync.outgoing then
        instance_cutoff(ctx, false)
        return
    end

    local state = track.lua_state.wssize_first_retry
    if state and (state.syn_seen or state.failed) then
        instance_cutoff(ctx)
        return
    end

    local is_syn = bitand(tcp.th_flags, TH_SYN + TH_ACK + TH_RST) == TH_SYN
    if not is_syn and (desync.l7payload ~= "tls_client_hello" or
       bitand(tcp.th_flags, TH_SYN + TH_ACK + TH_FIN + TH_RST) ~= TH_ACK or
       #(dis.payload or "") == 0) then return end

    if find_tcp_option(tcp.options, TCP_KIND_MD5) or
       find_tcp_option(tcp.options, TCP_KIND_AO) then return end

    if not state then
        state = {}
        track.lua_state.wssize_first_retry = state
    end

    if is_syn then
        state.syn_seen = true
        instance_cutoff(ctx)
        return
    end

    if state.reset_sent and os.time() - state.reset_sent_at >= 2 then
        state.failed = true
        instance_cutoff(ctx)
        return
    end

    if not state.reset_sent then
        local server = track.pos and track.pos.server and track.pos.server.tcp
        if not server or server.seq0 == nil or not allow_reset(desync) then return end

        local reset = deepcopy(dis)
        dis_reverse(reset)
        reset.payload, reset.tcp.options = "", {}
        reset.tcp.th_flags, reset.tcp.th_win = TH_RST, 0

        if not rawsend_dissect(reset, {ifout = desync.ifin, fwmark = 0}) then
            state.failed = true
            instance_cutoff(ctx)
            return
        end

        state.reset_sent = true
        state.reset_sent_at = os.time()

        reset = deepcopy(dis)
        reset.payload, reset.tcp.options = "", {}
        reset.tcp.th_flags, reset.tcp.th_win = TH_RST + TH_ACK, 0
        rawsend_dissect(reset, rawsend_opts_base(desync))
    end

    execution_plan_cancel(ctx)
    return VERDICT_DROP
end
