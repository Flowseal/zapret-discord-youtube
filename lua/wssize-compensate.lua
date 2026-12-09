local function handshake_options(tcp)
    local shift, seen_scale
    for _, option in ipairs(tcp.options or {}) do
        local kind = option.kind
        if kind == TCP_KIND_MD5 or kind == TCP_KIND_AO then return nil, true end
        if kind == TCP_KIND_SCALE and not seen_scale then
            seen_scale = true
            local data = option.data
            if type(data) == "string" and #data == 1 then
                local value = data:byte(1)
                if value <= 14 then shift = value end
            end
        end
    end
    return shift, false
end

local function authenticated(tcp)
    if tcp.options then
        for _, option in ipairs(tcp.options) do
            if option.kind == TCP_KIND_MD5 or option.kind == TCP_KIND_AO then return true end
        end
    end
    return false
end

function wssize_compensate(ctx, desync)
    local dis, track = desync.dis, desync.track
    local tcp = dis.tcp
    if not tcp or not track or dis.frag or dis.frag_off then
        return
    end

    local flags = bitand(tcp.th_flags, TH_SYN + TH_ACK + TH_FIN + TH_RST)
    local state = track.lua_state.wssize_compensate

    if desync.outgoing and flags == TH_SYN then
        local shift, signed = handshake_options(tcp)
        if signed then return end
        if #(dis.payload or "") > 0 or not shift or shift <= 1 then
            track.lua_state.wssize_compensate = nil
        elseif not state or state.syn_seq ~= tcp.th_seq then
            track.lua_state.wssize_compensate = {
                syn_seq = tcp.th_seq,
                multiplier = 2 ^ (shift - 1),
            }
        end
        return
    end

    if not state then return end
    if not desync.outgoing then
        if flags == TH_SYN + TH_ACK and tcp.th_ack == u32add(state.syn_seq, 1) then
            local shift, signed = handshake_options(tcp)
            if signed then return end
            state.scaling = shift ~= nil
            if state.scaling then
                instance_cutoff_shim(ctx, desync, false)
            else
                instance_cutoff_shim(ctx, desync)
            end
        end
        return
    end

    if not state.past_cutoff then
        if #(dis.payload or "") > 0 and not authenticated(tcp) then
            state.past_cutoff = true
        end
        return
    end

    if not state.scaling or bitand(flags, TH_ACK + TH_SYN + TH_RST) ~= TH_ACK then
        return
    end

    if tcp.th_win == 0 or tcp.th_win == 65535 then return end
    if tcp.options and tcp.options[1] and authenticated(tcp) then return end
    local window = tcp.th_win * state.multiplier
    if window > 65535 then window = 65535 end
    if window ~= tcp.th_win then
        tcp.th_win = window
        return VERDICT_MODIFY
    end
end
