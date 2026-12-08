-- v13.0
-- Painel MineColonies + AE2 (ATM10 - MC 1.21.1)
-- Perifericos: monitor, colony_integrator, me_bridge

local EXPORT_DIR = "up"
local REFRESH_INTERVAL = 4

-- 1. Validacao Inicial
local mon = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator")
local me = peripheral.find("me_bridge")

if not mon then error("Erro: Monitor nao encontrado!") end
if not colony then error("Erro: Colony Integrator nao encontrado!") end
if not me then error("Erro: ME Bridge nao encontrado!") end

mon.setTextScale(1)
local W, H = mon.getSize()

-- Estado da Aplicacao
local state = {
    screen = "MAIN", -- "MAIN" ou "DETAIL"
    tab = "BUILD",   -- "BUILD" ou "UPGRADE"
    selectedObra = nil,
    obras = { BUILD = {}, UPGRADE = {} },
    recursos = {},
    hitboxes = {},
    statusMsg = "",
    statusColor = colors.lightGray
}

-- Dicionario de Traducao de Estagios
local STAGE_MAP = {
    ["build_solid"] = "Construindo",
    ["DECORATE"]    = "Decorando",
    ["CLEAR"]       = "Limpando terreno",
    ["LEVEL"]       = "Nivelando",
    ["REMOVE_ENTITY"] = "Limpando area",
    ["BUILD"]       = "Construindo"
}

local function translateStage(stage)
    if not stage then return "Em andamento" end
    return STAGE_MAP[stage] or stage
end

-- Utilitarios de Desenho (Sem clear() no loop para evitar flickering)
local function drawBox(x, y, w, h, bg, fg, text, align)
    mon.setBackgroundColor(bg)
    mon.setTextColor(fg or colors.white)
    local blank = string.rep(" ", w)
    for row = 0, h - 1 do
        mon.setCursorPos(x, y + row)
        mon.write(blank)
    end
    if text then
        local txt = tostring(text)
        if #txt > w then txt = txt:sub(1, w) end
        local tx = x
        if align == "center" then
            tx = x + math.floor((w - #txt) / 2)
        elseif align == "right" then
            tx = x + w - #txt
        end
        local ty = y + math.floor((h - 1) / 2)
        mon.setCursorPos(tx, ty)
        mon.write(txt)
    end
end

local function writeAt(x, y, text, fg, bg)
    if bg then mon.setBackgroundColor(bg) end
    if fg then mon.setTextColor(fg) end
    mon.setCursorPos(x, y)
    mon.write(text)
end

local function addHitbox(x, y, w, h, action, data)
    table.insert(state.hitboxes, {
        x1 = x, y1 = y, x2 = x + w - 1, y2 = y + h - 1,
        action = action, data = data
    })
end

-- Logica de Dados: Obras
local function fetchWorkOrders()
    local ok, list = pcall(colony.getWorkOrders)
    if not ok or type(list) ~= "table" then return end

    local builds, upgrades = {}, {}
    for _, o in ipairs(list) do
        if o.type == "UPGRADE" then
            table.insert(upgrades, o)
        else
            table.insert(builds, o)
        end
    end
    state.obras.BUILD = builds
    state.obras.UPGRADE = upgrades
end

-- Logica de Dados: Recursos da Obra + Consulta AE2
local function fetchResources(obraId)
    local ok, resList = pcall(colony.getWorkOrderResources, obraId)
    if not ok or type(resList) ~= "table" then
        state.recursos = {}
        return
    end

    local filtrados = {}
    for _, r in ipairs(resList) do
        local delivering = r.delivering or 0
        local status = r.status or ""
        local faltam = (r.needs or 0) - (r.available or 0) - delivering

        -- Filtro obrigatorio: ocultar itens atendidos ou em entrega
        if faltam > 0 and delivering == 0 and status ~= "DELIVERING" and status ~= "HAVE" then
            local itemId = r.item and r.item.name or ""
            local aeCount = 0
            local craftable = false
            local fingerprint = nil

            if itemId ~= "" then
                -- Consulta limpa sem o hash NBT do MineColonies
                local okItem, aeItem = pcall(me.getItem, { name = itemId })
                if okItem and type(aeItem) == "table" then
                    aeCount = aeItem.count or 0
                    craftable = aeItem.isCraftable or false
                    fingerprint = aeItem.fingerprint
                end
            end

            table.insert(filtrados, {
                displayName = r.displayName or itemId,
                itemId = itemId,
                faltam = faltam,
                aeCount = aeCount,
                craftable = craftable,
                fingerprint = fingerprint
            })
        end
    end
    state.recursos = filtrados
end

-- Acoes do ME Bridge (Exportar e Craftar)
local function exportItemToChest(item)
    if item.aeCount <= 0 or item.itemId == "" then return 0 end
    local qtdEnviar = math.min(item.faltam, item.aeCount)
    
    -- Payload limpo (sem NBT do MineColonies)
    local payload = { name = item.itemId, count = qtdEnviar }
    if item.fingerprint then
        payload = { fingerprint = item.fingerprint, count = qtdEnviar }
    end

    local ok, exported = pcall(me.exportItem, EXPORT_DIR, payload)
    if ok and type(exported) == "number" then
        return exported
    end
    return 0
end

local function craftItemInAE2(item)
    if not item.craftable or item.itemId == "" then return false end
    local qtdCraft = item.faltam - item.aeCount
    if qtdCraft <= 0 then return false end

    local ok, res = pcall(me.craftItem, { name = item.itemId, count = qtdCraft })
    return ok and res ~= false
end

-- Renderizacao: Tela Principal
local function renderMain()
    state.hitboxes = {}
    drawBox(1, 1, W, H, colors.black)

    -- Abas no Topo
    local tabW = math.floor(W / 2)
    local bCount = #state.obras.BUILD
    local uCount = #state.obras.UPGRADE

    local bgBuild = (state.tab == "BUILD") and colors.blue or colors.gray
    local bgUpgrade = (state.tab == "UPGRADE") and colors.blue or colors.gray

    drawBox(1, 1, tabW, 3, bgBuild, colors.white, "BUILD (" .. bCount .. ")", "center")
    addHitbox(1, 1, tabW, 3, "TAB", "BUILD")

    drawBox(tabW + 1, 1, W - tabW, 3, bgUpgrade, colors.white, "UPGRADE (" .. uCount .. ")", "center")
    addHitbox(tabW + 1, 1, W - tabW, 3, "TAB", "UPGRADE")

    -- Lista de Cards de Obras
    local lista = state.obras[state.tab] or {}
    local y = 5
    if #lista == 0 then
        writeAt(3, y + 1, "Nenhuma obra nesta categoria.", colors.lightGray, colors.black)
    else
        for _, obra in ipairs(lista) do
            if y + 2 > H - 1 then break end
            local cardBg = obra.isClaimed and colors.gray or colors.brown
            drawBox(2, y, W - 2, 2, cardBg)

            local titulo = (obra.displayName or "Obra") .. " (NV " .. tostring(obra.targetLevel or "?") .. ")"
            if #titulo > W - 6 then titulo = titulo:sub(1, W - 6) end
            writeAt(3, y, titulo, colors.white, cardBg)

            local statusTxt = obra.isClaimed and ("Estagio: " .. translateStage(obra.stage)) or "AGUARDANDO BUILDER"
            local statusCol = obra.isClaimed and colors.lime or colors.yellow
            writeAt(3, y + 1, statusTxt, statusCol, cardBg)

            addHitbox(2, y, W - 2, 2, "OPEN_OBRA", obra)
            y = y + 3
        end
    end
end

-- Renderizacao: Tela de Detalhes da Obra
local function renderDetail()
    state.hitboxes = {}
    drawBox(1, 1, W, H, colors.black)

    local obra = state.selectedObra
    if not obra then return end

    -- Botao VOLTAR (Topo Esquerdo)
    drawBox(2, 2, 10, 3, colors.red, colors.white, "VOLTAR", "center")
    addHitbox(2, 2, 10, 3, "BACK", nil)

    -- Titulo da Obra
    local titulo = (obra.displayName or "Obra") .. " (NV " .. tostring(obra.targetLevel or "?") .. ")"
    local maxTitleW = W - 30
    if #titulo > maxTitleW then titulo = titulo:sub(1, maxTitleW) end
    writeAt(14, 2, titulo, colors.white, colors.black)
    writeAt(14, 3, "Estagio: " .. translateStage(obra.stage), colors.lightGray, colors.black)

    -- Verifica se o Builder assumiu a obra
    if not obra.isClaimed then
        local boxW = math.min(36, W - 4)
        local bx = math.floor((W - boxW) / 2)
        local by = math.floor(H / 2) - 2
        drawBox(bx, by, boxW, 5, colors.orange, colors.black, "AGUARDANDO BUILDER", "center")
        return
    end

    -- Botao Verde Solido de 3 Linhas [ ENVIAR TUDO ] no Topo Direito
    local btnAllW = 16
    local btnAllX = W - btnAllW
    drawBox(btnAllX, 2, btnAllW, 3, colors.green, colors.white, "[ ENVIAR TUDO ]", "center")
    addHitbox(btnAllX, 2, btnAllW, 3, "SEND_ALL", nil)

    -- Cabecalho da Tabela
    local headerY = 6
    drawBox(1, headerY, W, 1, colors.gray, colors.white)
    writeAt(2, headerY, "QTD", colors.white, colors.gray)
    writeAt(8, headerY, "ITEM", colors.white, colors.gray)
    writeAt(W - 16, headerY, "AE2", colors.white, colors.gray)
    writeAt(W - 9, headerY, "ACAO", colors.white, colors.gray)

    -- Linhas de Recursos
    local y = headerY + 1
    if #state.recursos == 0 then
        writeAt(2, y + 1, "Todos os recursos ja foram entregues!", colors.lime, colors.black)
    else
        for _, item in ipairs(state.recursos) do
            if y > H - 2 then break end

            -- Coluna QTD
            writeAt(2, y, tostring(item.faltam), colors.yellow, colors.black)

            -- Coluna ITEM
            local maxItemW = W - 26
            local nome = item.displayName
            if #nome > maxItemW then nome = nome:sub(1, maxItemW) end
            writeAt(8, y, nome, colors.white, colors.black)

            -- Coluna AE2
            local aeStr = tostring(item.aeCount)
            local aeCol = (item.aeCount >= item.faltam) and colors.lime or ((item.aeCount > 0) and colors.orange or colors.red)
            writeAt(W - 16, y, aeStr, aeCol, colors.black)

            -- Coluna ACAO (ENVIAR ou CRAFT)
            if item.aeCount > 0 then
                drawBox(W - 9, y, 8, 1, colors.green, colors.white, "ENVIAR", "center")
                addHitbox(W - 9, y, 8, 1, "SEND_ONE", item)
            elseif item.craftable then
                drawBox(W - 9, y, 8, 1, colors.cyan, colors.black, "CRAFT", "center")
                addHitbox(W - 9, y, 8, 1, "CRAFT_ONE", item)
            else
                writeAt(W - 9, y, "FALTA", colors.red, colors.black)
            end

            y = y + 1
        end
    end

    -- Barra de Status Inferior
    if state.statusMsg ~= "" then
        drawBox(1, H, W, 1, colors.gray, state.statusColor, " " .. state.statusMsg, "left")
    end
end

local function refreshScreen(forceClear)
    if forceClear then
        mon.setBackgroundColor(colors.black)
        mon.clear()
    end
    if state.screen == "MAIN" then
        fetchWorkOrders()
        renderMain()
    else
        if state.selectedObra then
            -- Atualiza status isClaimed da obra selecionada
            fetchWorkOrders()
            local lista = state.obras[state.selectedObra.type] or {}
            for _, o in ipairs(lista) do
                if o.id == state.selectedObra.id then
                    state.selectedObra = o
                    break
                end
            end
            if state.selectedObra.isClaimed then
                fetchResources(state.selectedObra.id)
            end
        end
        renderDetail()
    end
end

-- Loop Principal de Eventos (Toque + Timer)
refreshScreen(true)
local timerId = os.startTimer(REFRESH_INTERVAL)

while true do
    local event, p1, p2, p3 = os.pullEvent()

    if event == "timer" and p1 == timerId then
        refreshScreen(false)
        timerId = os.startTimer(REFRESH_INTERVAL)

    elseif event == "monitor_touch" then
        local tx, ty = p2, p3
        for _, box in ipairs(state.hitboxes) do
            if tx >= box.x1 and tx <= box.x2 and ty >= box.y1 and ty <= box.y2 then
                if box.action == "TAB" then
                    state.tab = box.data
                    refreshScreen(true)

                elseif box.action == "OPEN_OBRA" then
                    state.selectedObra = box.data
                    state.screen = "DETAIL"
                    state.statusMsg = ""
                    refreshScreen(true)

                elseif box.action == "BACK" then
                    state.screen = "MAIN"
                    state.selectedObra = nil
                    refreshScreen(true)

                elseif box.action == "SEND_ONE" then
                    local qtd = exportItemToChest(box.data)
                    if qtd > 0 then
                        state.statusMsg = "Enviado: " .. qtd .. "x " .. box.data.displayName
                        state.statusColor = colors.lime
                    else
                        state.statusMsg = "Falha ao exportar " .. box.data.displayName
                        state.statusColor = colors.red
                    end
                    refreshScreen(false)

                elseif box.action == "CRAFT_ONE" then
                    local ok = craftItemInAE2(box.data)
                    if ok then
                        state.statusMsg = "Craft iniciado: " .. box.data.displayName
                        state.statusColor = colors.cyan
                    else
                        state.statusMsg = "Erro/Falta ingredientes p/ craftar!"
                        state.statusColor = colors.red
                    end
                    refreshScreen(false)

                elseif box.action == "SEND_ALL" then
                    local totalItens = 0
                    for _, item in ipairs(state.recursos) do
                        if item.aeCount > 0 then
                            totalItens = totalItens + exportItemToChest(item)
                        end
                    end
                    state.statusMsg = "Lote concluido: " .. totalItens .. " itens enviados!"
                    state.statusColor = colors.lime
                    refreshScreen(false)
                end
                break
            end
        end
    end
end
