-- v11 (Painel Colonia + ME Bridge - Exportacao corrigida para ATM10 1.21.1)
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- Validacao inicial
local perifericos = {
  { obj = monitor, nome = "Monitor" },
  { obj = colony,  nome = "Colony Integrator" },
  { obj = me,      nome = "ME Bridge" }
}

for _, item in ipairs(perifericos) do
  if not item.obj then
    print("Erro: " .. item.nome .. " nao encontrado!")
    return
  end
end

-- Lado onde o bau/postbox esta encostado no ME Bridge
-- Opcoes: "up", "down", "north", "south", "east", "west"
local LADO_BAU = "up"

monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local msgStatusAcao = nil
local corStatusAcao = colors.lime

-- Areas clicaveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local cardsClicaveis = {}
local botoesItemClicaveis = {}

-- Helpers visuais
local function preencherCaixa(x, y, larg, alt, cor)
  if larg <= 0 or alt <= 0 then return end
  monitor.setBackgroundColor(cor)
  for linha = 0, alt - 1 do
    monitor.setCursorPos(x, y + linha)
    monitor.write(string.rep(" ", larg))
  end
end

local function escrever(x, y, texto, corTexto, corFundo)
  monitor.setCursorPos(x, y)
  if corTexto then monitor.setTextColor(corTexto) end
  if corFundo then monitor.setBackgroundColor(corFundo) end
  monitor.write(texto)
  monitor.setBackgroundColor(colors.black)
  monitor.setTextColor(colors.white)
end

local function clicouEm(tx, ty, area)
  return area and area.x1 and tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
end

-- Traducao de estagios tecnicos do MineColonies
local function traduzirEstagio(stage)
  local s = tostring(stage or ""):upper()
  if s == "" then return "Em andamento" end
  if s:find("SOLID") then return "Nivelando" end
  if s:find("DECORATE") then return "Decorando" end
  if s:find("CLEAR") then return "Limpando terreno" end
  if s:find("STRUCTURE") or s:find("BUILD") then return "Construindo" end
  if s:find("REMOVE") or s:find("DESTROY") then return "Demolindo" end
  if s:find("ENTIT") then return "Finalizando" end
  return tostring(stage)
end

local function contarObras(ordens)
  local builds, upgrades = 0, 0
  for _, obra in ipairs(ordens) do
    local t = tostring(obra.type or ""):upper()
    if t == "BUILD" then builds = builds + 1
    elseif t == "UPGRADE" then upgrades = upgrades + 1 end
  end
  return builds, upgrades
end

-- Extrai o ID tecnico e o NBT do item retornado pelo Colony Integrator
local function extrairInfoItem(r)
  local id, nbt = nil, nil
  if type(r.item) == "table" then
    id = r.item.name or r.item.id
    nbt = r.item.nbt
  elseif type(r.item) == "string" then
    id = r.item
  end
  id = id or r.name or r.id
  nbt = nbt or r.nbt
  return id, nbt
end

-- Consulta o estoque real do item no ME Bridge (suporta count e amount)
local function checarNoAE2(itemId, nbt)
  if not itemId or itemId == "" then
    return 0, false, false, nil
  end

  local filtroComNbt = { name = itemId }
  if nbt and nbt ~= "" then
    filtroComNbt.nbt = nbt
  end

  local ok1, info = pcall(me.getItem, filtroComNbt)
  local filtroUsado = filtroComNbt

  -- Se nao achou com NBT (ex: itens normais que no AE2 nao usam hash nbt), consulta so pelo name
  if (not ok1 or type(info) ~= "table" or ((info.count or info.amount or 0) == 0)) and nbt then
    local filtroSimples = { name = itemId }
    local ok2, info2 = pcall(me.getItem, filtroSimples)
    if ok2 and type(info2) == "table" then
      info = info2
      filtroUsado = filtroSimples
    end
  end

  local qtdAE = 0
  local craftavel = false

  if type(info) == "table" then
    qtdAE = info.count or info.amount or 0
    craftavel = info.isCraftable or false
  end

  if not craftavel and me.isCraftable then
    local okC, resC = pcall(me.isCraftable, filtroUsado)
    if okC and resC then craftavel = true end
  end

  local craftando = false
  if me.isCrafting then
    local okCr, resCr = pcall(me.isCrafting, filtroUsado)
    if okCr and resCr then craftando = true end
  end

  return qtdAE, craftavel, craftando, filtroUsado
end

-- Exporta um unico item para o bau no ATM10 (MC 1.21.1)
local function exportarItemParaBau(itemObj, qtdDesejada)
  if not itemObj.itemId or itemObj.qtdAE <= 0 then
    return 0, "Sem estoque no AE2"
  end

  local qtdEnviar = math.min(qtdDesejada, itemObj.qtdAE)
  local filtro = {
    name = itemObj.itemId,
    count = qtdEnviar
  }
  if itemObj.filtroAE and itemObj.filtroAE.nbt then
    filtro.nbt = itemObj.filtroAE.nbt
  end

  -- Assinatura oficial do Advanced Peripherals 1.21.1: exportItem(filtro, direcao)
  local ok, res = pcall(me.exportItem, filtro, LADO_BAU)

  if not ok then
    return 0, tostring(res)
  end

  local enviados = tonumber(res) or 0
  if enviados > 0 then
    return enviados, nil
  end

  return 0, "Retornou 0 (bau cheio ou lado '" .. LADO_BAU .. "' incorreto)"
end

-- Coleta apenas os itens que realmente faltam na obra (oculta o que ja esta em entrega)
local function obterItensFaltandoObra(obraId)
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraId)
  local lista = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local statusStr = tostring(r.status or ""):upper()
      local falta = nec - (disp + entr)

      local jaCoberto = (entr > 0) or (statusStr == "DELIVERING") or (statusStr == "HAVE")

      if not jaCoberto and (falta > 0 or statusStr == "DONT_HAVE" or statusStr == "NEED_MORE") then
        local qtdFalta = math.max(falta, 1)
        local itemId, nbt = extrairInfoItem(r)
        local qtdAE, craftavel, craftando, filtroAE = checarNoAE2(itemId, nbt)

        table.insert(lista, {
          count = qtdFalta,
          name = tostring(r.displayName or "Item"),
          itemId = itemId,
          nbt = nbt,
          qtdAE = qtdAE,
          craftavel = craftavel,
          craftando = craftando,
          filtroAE = filtroAE
        })
      end
    end
  end

  return lista
end

-- Cabeçalho Tela Principal
local function desenharHeaderAbas(qtdBuild, qtdUpgrade)
  preencherCaixa(1, 1, w, 3, colors.blue)

  local nomeColonia = (colony.getColonyName and colony.getColonyName()) or "PAINEL DA COLONIA"
  escrever(2, 1, nomeColonia:upper(), colors.white, colors.blue)

  local txtBuild = " BUILD (" .. qtdBuild .. ") "
  local txtUpgrade = " UPGRADE (" .. qtdUpgrade .. ") "

  local xBuild = 2
  local xUpgrade = xBuild + #txtBuild + 2

  areaAbaBuild = { x1 = xBuild, x2 = xBuild + #txtBuild - 1, y1 = 2, y2 = 3 }
  areaAbaUpgrade = { x1 = xUpgrade, x2 = xUpgrade + #txtUpgrade - 1, y1 = 2, y2 = 3 }

  local corFundoBuild = (abaAtual == "BUILD") and colors.green or colors.gray
  local corTextoBuild = (abaAtual == "BUILD") and colors.white or colors.lightGray
  preencherCaixa(xBuild, 2, #txtBuild, 2, corFundoBuild)
  escrever(xBuild, 3, txtBuild, corTextoBuild, corFundoBuild)

  local corFundoUpg = (abaAtual == "UPGRADE") and colors.cyan or colors.gray
  local corTextoUpg = (abaAtual == "UPGRADE") and colors.black or colors.lightGray
  preencherCaixa(xUpgrade, 2, #txtUpgrade, 2, corFundoUpg)
  escrever(xUpgrade, 3, txtUpgrade, corTextoUpg, corFundoUpg)
end

-- Cabeçalho Tela Detalhe
local function desenharHeaderDetalhe(titulo)
  preencherCaixa(1, 1, w, 3, colors.blue)

  local maxTit = w - 11
  if #titulo > maxTit then
    titulo = titulo:sub(1, maxTit - 2) .. ".."
  end
  escrever(2, 2, titulo, colors.white, colors.blue)

  areaVoltar = { x1 = w - 8, x2 = w, y1 = 1, y2 = 3 }
  preencherCaixa(w - 8, 1, 9, 3, colors.red)
  escrever(w - 6, 2, "VOLTAR", colors.white, colors.red)
end

-- TELA 1: Abas BUILD e UPGRADE
local function desenharTelaAbas(limpar)
  if limpar then
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
  end

  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)
  desenharHeaderAbas(qtdBuild, qtdUpgrade)
  cardsClicaveis = {}

  local y = 5
  local encontrou = false
  local ocultas = 0

  for _, obra in ipairs(ordens) do
    local tipoObra = tostring(obra.type or ""):upper()

    if tipoObra == abaAtual then
      encontrou = true
      if y + 1 >= h then
        ocultas = ocultas + 1
      else
        local nome = tostring(obra.displayName or "Construcao")
        local nivel = tostring(obra.targetLevel or obra.level or "?")
        local cardLarg = w - 2

        table.insert(cardsClicaveis, {
          x1 = 1,
          x2 = w,
          y1 = y,
          y2 = y + 1,
          obra = obra
        })

        preencherCaixa(2, y, cardLarg, 2, colors.gray)

        local badge = " NV " .. nivel .. " "
        local corBadge = (abaAtual == "BUILD") and colors.green or colors.cyan
        local corTxtBadge = (abaAtual == "BUILD") and colors.white or colors.black
        escrever(2 + cardLarg - #badge, y, badge, corTxtBadge, corBadge)

        local maxNome = cardLarg - #badge - 2
        if #nome > maxNome then
          nome = nome:sub(1, maxNome - 2) .. ".."
        end
        escrever(3, y, nome, colors.white, colors.gray)

        if obra.isClaimed then
          local fasePt = traduzirEstagio(obra.stage)
          escrever(3, y + 1, "> Em obra (" .. fasePt .. ") [Ver]", colors.yellow, colors.gray)
        else
          escrever(3, y + 1, "> Aguardando builder [Ver]", colors.orange, colors.gray)
        end

        y = y + 3
      end
    end
  end

  if y < h then
    preencherCaixa(1, y, w, h - y, colors.black)
  end

  if not encontrou then
    local msg = "Nenhuma obra de " .. abaAtual .. " na fila"
    escrever(math.floor((w - #msg) / 2) + 1, math.floor(h / 2), msg, colors.gray, colors.black)
  end

  if ocultas > 0 then
    desenharFooter("Toque na obra | +" .. ocultas .. " abaixo")
  else
    desenharFooter("Toque em uma obra para abrir")
  end
end

-- TELA 2: Detalhes da Obra
local function desenharTelaDetalhe(limpar)
  if limpar then
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
  end

  if not obraSelecionada then
    telaAtual = "ABAS"
    desenharTelaAbas(true)
    return
  end

  local okOrdens, ordens = pcall(colony.getWorkOrders)
  if okOrdens and type(ordens) == "table" then
    for _, o in ipairs(ordens) do
      if o.id == obraSelecionada.id then
        obraSelecionada = o
        break
      end
    end
  end

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  areaEnviarTudo = {}
  botoesItemClicaveis = {}

  -- Caso 1: Obra SEM Builder
  if not obraSelecionada.isClaimed then
    preencherCaixa(1, 4, w, h - 4, colors.black)
    local boxLarg = w - 4
    local boxY = math.floor(h / 2) - 2
    preencherCaixa(3, boxY, boxLarg, 5, colors.gray)

    local tituloAviso = "AGUARDANDO BUILDER"
    escrever(math.floor((w - #tituloAviso) / 2) + 1, boxY + 1, tituloAviso, colors.orange, colors.gray)

    local msg1 = "Nenhum builder esta trabalhando nesta obra."
    if #msg1 > boxLarg - 2 then
      msg1 = "Nenhum builder atribuido!"
    end
    escrever(math.floor((w - #msg1) / 2) + 1, boxY + 3, msg1, colors.white, colors.gray)

    desenharFooter("Toque em VOLTAR para retornar")
    return
  end

  -- Caso 2: Obra COM Builder ativo
  local txtBtnTudo = " ENVIAR TUDO "
  local bxTudo = w - #txtBtnTudo
  areaEnviarTudo = { x1 = bxTudo, x2 = w - 1, y1 = 4, y2 = 6 }

  preencherCaixa(1, 4, bxTudo - 1, 3, colors.black)
  preencherCaixa(bxTudo, 4, #txtBtnTudo, 3, colors.green)
  escrever(bxTudo, 5, txtBtnTudo, colors.white, colors.green)

  local maxTextoEsq = bxTudo - 3
  local fasePt = traduzirEstagio(obraSelecionada.stage)
  escrever(2, 5, "Builder: " .. fasePt, colors.lime, colors.black)

  if msgStatusAcao then
    local msg1 = msgStatusAcao:sub(1, maxTextoEsq)
    escrever(2, 6, msg1, corStatusAcao, colors.black)
  end

  -- Cabeçalho da tabela
  local colAE2 = w - 17
  local colAcao = w - 7

  preencherCaixa(1, 7, w, 2, colors.black)
  escrever(2, 7, "QTD", colors.yellow)
  escrever(8, 7, "ITEM SOLICITADO", colors.yellow)
  escrever(colAE2, 7, "AE2", colors.yellow)
  escrever(colAcao, 7, "ACAO", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  local faltando = obterItensFaltandoObra(obraSelecionada.id)

  if #faltando == 0 then
    preencherCaixa(1, 9, w, h - 9, colors.black)
    escrever(2, 10, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 9
  for _, req in ipairs(faltando) do
    if linha > h - 1 then
      escrever(2, h, "... e mais " .. (#faltando - (linha - 9)) .. " itens ocultos", colors.lightGray)
      break
    end

    preencherCaixa(1, linha, w, 1, colors.black)

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE2 - 10
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    local statusAE, corAE
    if req.qtdAE >= req.count then
      statusAE = "TEM " .. req.qtdAE
      corAE = colors.lime
    elseif req.qtdAE > 0 then
      statusAE = "TEM " .. req.qtdAE
      corAE = colors.yellow
    elseif req.craftando then
      statusAE = "CRAFTING"
      corAE = colors.yellow
    elseif req.craftavel then
      statusAE = "CRAFT"
      corAE = colors.cyan
    else
      statusAE = "S/PAT"
      corAE = colors.red
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)
    escrever(colAE2, linha, statusAE, corAE)

    if req.qtdAE > 0 then
      local txtBtn = "ENVIAR"
      escrever(colAcao, linha, txtBtn, colors.black, colors.lime)
      table.insert(botoesItemClicaveis, {
        x1 = colAcao,
        x2 = colAcao + #txtBtn - 1,
        y1 = linha,
        y2 = linha,
        item = req
      })
    else
      escrever(colAcao + 2, linha, "--", colors.gray)
    end

    linha = linha + 1
  end

  if linha < h then
    preencherCaixa(1, linha, w, h - linha, colors.black)
  end

  if linha <= h - 1 then
    desenharFooter("Toque em ENVIAR ou ENVIAR TUDO")
  end
end

-- Renderizador central
local function renderizar(limpar)
  if telaAtual == "ABAS" then
    desenharTelaAbas(limpar)
  else
    desenharTelaDetalhe(limpar)
  end
end

-- Loop principal
renderizar(true)
local timerId = os.startTimer(5)

while true do
  local event, p1, p2, p3 = os.pullEvent()

  if event == "monitor_touch" then
    local tx, ty = tonumber(p2), tonumber(p3)

    if telaAtual == "ABAS" then
      if clicouEm(tx, ty, areaAbaBuild) and abaAtual ~= "BUILD" then
        abaAtual = "BUILD"
        renderizar(true)
      elseif clicouEm(tx, ty, areaAbaUpgrade) and abaAtual ~= "UPGRADE" then
        abaAtual = "UPGRADE"
        renderizar(true)
      else
        for _, card in ipairs(cardsClicaveis) do
          if clicouEm(tx, ty, card) then
            obraSelecionada = card.obra
            msgStatusAcao = nil
            telaAtual = "DETALHE"
            renderizar(true)
            break
          end
        end
      end

    elseif telaAtual == "DETALHE" then
      if clicouEm(tx, ty, areaVoltar) then
        obraSelecionada = nil
        msgStatusAcao = nil
        telaAtual = "ABAS"
        renderizar(true)

      elseif clicouEm(tx, ty, areaEnviarTudo) then
        local itens = obterItensFaltandoObra(obraSelecionada.id)
        local totalTipos, totalQtd = 0, 0
        for _, it in ipairs(itens) do
          if it.qtdAE > 0 then
            local env = exportarItemParaBau(it, it.count)
            if env > 0 then
              totalTipos = totalTipos + 1
              totalQtd = totalQtd + env
            end
          end
        end
        if totalTipos > 0 then
          msgStatusAcao = string.format("Enviados %d itens (%d un.)", totalTipos, totalQtd)
          corStatusAcao = colors.lime
        else
          msgStatusAcao = "Nada exportado (verifique bau)"
          corStatusAcao = colors.orange
        end
        renderizar(false)

      else
        for _, btn in ipairs(botoesItemClicaveis) do
          if clicouEm(tx, ty, btn) then
            local env, err = exportarItemParaBau(btn.item, btn.item.count)
            if env > 0 then
              msgStatusAcao = string.format("Enviado: %dx %s", env, btn.item.name)
              corStatusAcao = colors.lime
            else
              msgStatusAcao = "Erro: " .. tostring(err)
              corStatusAcao = colors.red
            end
            renderizar(false)
            break
          end
        end
      end
    end

  elseif event == "timer" and p1 == timerId then
    renderizar(false)
    timerId = os.startTimer(5)
  end
end
