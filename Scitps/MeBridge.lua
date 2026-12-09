-- v15.0 - visual redesenhado (tema de cores centralizado, cards com faixa de destaque, zebra striping)
-- 1. Busca os perifericos
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- 2. Valida cada periferico antes de iniciar o programa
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

-- Lado onde o bau/postbox esta encostado no ME Bridge ("top", "bottom", "front", "back", "left", "right" ou "up", "down", "north", "south", "east", "west")
-- O "@" na frente eh obrigatorio (API trata string sem @ como nome de periferico na rede CC)
local LADO_BAU = "@top"

-- ============================================================
-- TEMA DE CORES (altere aqui pra customizar a paleta inteira)
-- ============================================================
local TEMA = {
  bg          = colors.black,
  header      = colors.blue,
  headerFaixa = colors.lightBlue,
  headerTxt   = colors.white,

  tabInativa     = colors.gray,
  tabInativaTxt  = colors.lightGray,
  tabBuild       = colors.green,
  tabBuildTxt    = colors.white,
  tabUpgrade     = colors.cyan,
  tabUpgradeTxt  = colors.black,

  card       = colors.gray,
  cardFaixaBuild   = colors.lime,
  cardFaixaUpgrade = colors.cyan,
  cardTitulo = colors.white,
  cardSub    = colors.yellow,
  cardSubEspera = colors.orange,
  badgeTxt   = colors.white,

  linhaZebraA = colors.black,
  linhaZebraB = colors.gray,
  colHeader   = colors.yellow,
  divisor     = colors.gray,

  btnEnviar     = colors.green,
  btnEnviarTxt  = colors.white,
  btnCraft      = colors.cyan,
  btnCraftTxt   = colors.black,
  btnVoltar     = colors.red,
  btnVoltarTxt  = colors.white,

  ok      = colors.lime,
  parcial = colors.yellow,
  craft   = colors.cyan,
  semPat  = colors.red,

  footerBg  = colors.gray,
  footerTxt = colors.lightGray,

  texto      = colors.white,
  textoMuted = colors.lightGray,
}

-- 3. Configuracao do Monitor
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local mensagemAcao = nil
local corMensagemAcao = TEMA.ok

-- Guarda as areas clicaveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local areaCraftarTudo = {}
local cardsClicaveis = {}
local botoesAcaoItem = {}

-- Helper para preencher blocos de cor
local function preencherCaixa(x, y, larg, alt, cor)
  if larg <= 0 or alt <= 0 then return end
  monitor.setBackgroundColor(cor)
  for linha = 0, alt - 1 do
    monitor.setCursorPos(x, y + linha)
    monitor.write(string.rep(" ", larg))
  end
end

-- Helper para escrever texto posicionado
local function escrever(x, y, texto, corTexto, corFundo)
  monitor.setCursorPos(x, y)
  if corTexto then monitor.setTextColor(corTexto) end
  if corFundo then monitor.setBackgroundColor(corFundo) end
  monitor.write(texto)
  monitor.setBackgroundColor(TEMA.bg)
  monitor.setTextColor(TEMA.texto)
end

-- Helper para escrever texto centralizado numa largura
local function escreverCentralizado(x, y, larg, texto, corTexto, corFundo)
  local offset = math.max(math.floor((larg - #texto) / 2), 0)
  escrever(x + offset, y, texto, corTexto, corFundo)
end

-- Helper para verificar clique dentro de uma area
local function clicouEm(tx, ty, area)
  return area and area.x1 and tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

-- Traduz os estagios tecnicos do MineColonies para portugues
local function traduzirEstagio(estagio)
  local s = tostring(estagio or ""):upper()
  if s == "" or s == "NIL" then return "Em andamento" end
  if s:find("SOLID") then return "Nivelando" end
  if s:find("DECORATE") then return "Decorando" end
  if s:find("CLEAR") then return "Limpando terreno" end
  if s:find("STRUCTURE") or s:find("BUILD") then return "Construindo" end
  if s:find("REMOVE") or s:find("DESTROY") then return "Demolindo" end
  if s:find("ENTIT") then return "Finalizando" end
  return tostring(estagio)
end

-- Conta quantas obras existem em cada categoria
local function contarObras(ordens)
  local builds, upgrades = 0, 0
  for _, obra in ipairs(ordens) do
    local t = tostring(obra.type or ""):upper()
    if t == "BUILD" then
      builds = builds + 1
    elseif t == "UPGRADE" then
      upgrades = upgrades + 1
    end
  end
  return builds, upgrades
end

-- Barra inferior padrao
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, TEMA.footerBg)
  preencherCaixa(1, h, 1, 1, TEMA.headerFaixa)
  escrever(3, h, texto, TEMA.footerTxt, TEMA.footerBg)
end

-- Extrai ID limpo do item do Colony Integrator (ignora hash NBT do MineColonies)
local function extrairDadosItem(r)
  local itemId = nil

  if type(r.item) == "table" then
    itemId = r.item.name or r.item.id
  elseif type(r.item) == "string" then
    itemId = r.item
  end

  itemId = itemId or r.id or r.name

  if type(itemId) == "string" and not itemId:find(":") then
    itemId = "minecraft:" .. itemId
  end

  return itemId
end

-- Consulta o estoque e status no AE2 sem enviar NBT sujo
local function checarItemAE2(itemId, qtdFalta)
  if not itemId then
    return "SEM_ID", 0, false, nil
  end

  local filtro = { name = itemId }
  local ok, info = pcall(me.getItem, filtro)

  local qtdAE = 0
  local craftavel = false

  if ok and type(info) == "table" then
    qtdAE = info.count or info.amount or 0
    craftavel = info.isCraftable or false
  end

  if not craftavel then
    local okCraft, resCraft = pcall(me.isCraftable, filtro)
    if okCraft and resCraft then
      craftavel = true
    end
  end

  if qtdAE >= qtdFalta then
    return "OK", qtdAE, craftavel, filtro
  elseif qtdAE > 0 then
    return "PARCIAL", qtdAE, craftavel, filtro
  elseif craftavel then
    return "CRAFT", 0, true, filtro
  end

  return "S/PAT", 0, false, filtro
end

-- Exporta um unico item para o bau encostado no ME Bridge usando LADO_BAU ("@top")
local function exportarItemUnico(item)
  if not item or not item.filtroAE or item.qtdAE <= 0 then
    return false, "Sem estoque no AE2."
  end

  local qtdEnviar = math.min(item.qtdAE, item.count)
  local payload = { name = item.filtroAE.name, count = qtdEnviar }

  local ok, res = pcall(me.exportItem, LADO_BAU, payload)

  if not ok then
    return false, tostring(res)
  end

  local enviados = tonumber(res) or 0
  if enviados > 0 then
    return true, string.format("Enviado %dx %s!", enviados, item.name)
  end

  return false, "0 enviados (bau cheio ou lado errado?)"
end

-- Exporta todos os itens disponiveis da obra atual
local function exportarTodosItens(listaItens)
  local tiposEnviados = 0
  local totalUnidades = 0
  local ultimoErro = nil

  for _, item in ipairs(listaItens) do
    if item.qtdAE > 0 and item.filtroAE then
      local qtdEnviar = math.min(item.qtdAE, item.count)
      local payload = { name = item.filtroAE.name, count = qtdEnviar }

      local ok, res = pcall(me.exportItem, LADO_BAU, payload)
      if ok and (tonumber(res) or 0) > 0 then
        tiposEnviados = tiposEnviados + 1
        totalUnidades = totalUnidades + (tonumber(res) or 0)
      elseif not ok then
        ultimoErro = tostring(res)
      end
    end
  end

  if totalUnidades > 0 then
    return true, string.format("Enviados %d unid. (%d itens)!", totalUnidades, tiposEnviados)
  elseif ultimoErro then
    return false, ultimoErro
  end

  return false, "Nenhum item disponivel no AE2."
end

-- Solicita autocrafting de um unico item no AE2
local function craftarItemUnico(item)
  if not item or not item.filtroAE or not item.craftavel then
    return false, "Item sem pattern no AE2."
  end

  local qtdCraftar = math.max(item.count - item.qtdAE, 1)
  local payload = { name = item.filtroAE.name, count = qtdCraftar }

  local ok, res = pcall(me.craftItem, payload)
  if not ok then
    return false, tostring(res)
  end

  if res == false then
    return false, "Faltam ingredientes/CPU p/ craft!"
  end

  return true, string.format("Craft iniciado: %dx %s!", qtdCraftar, item.name)
end

-- Solicita autocrafting de todos os itens faltantes com pattern
local function craftarTodosItens(listaItens)
  local pedidos = 0
  local falhas = 0

  for _, item in ipairs(listaItens) do
    local faltaNoAE = item.count - item.qtdAE
    if faltaNoAE > 0 and item.craftavel and item.filtroAE then
      local payload = { name = item.filtroAE.name, count = faltaNoAE }
      local ok, res = pcall(me.craftItem, payload)
      if ok and res ~= false then
        pedidos = pedidos + 1
      else
        falhas = falhas + 1
      end
    end
  end

  if pedidos > 0 then
    if falhas > 0 then
      return true, string.format("Craftando %d itens (%d sem insumo).", pedidos, falhas)
    end
    return true, string.format("Craft solicitado p/ %d itens!", pedidos)
  elseif falhas > 0 then
    return false, "Faltam insumos ou CPU Livre no AE2."
  end

  return false, "Nenhum item faltante tem pattern."
end

-- Busca apenas itens que ainda NAO estao cobertos pela Warehouse/Carteiro
local function obterItensFaltandoObra(obraId)
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraId)
  local faltando = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local st = tostring(r.status or ""):upper()

      -- Oculta o que ja esta entregue ou reservado na Warehouse/Carteiro
      local jaCoberto = (entr > 0) or (st == "DELIVERING") or (st == "HAVE")
      local falta = nec - (disp + entr)

      if not jaCoberto and (falta > 0 or st == "DONT_HAVE" or st == "NEED_MORE") then
        local qtdReal = math.max(falta, 1)
        local itemId = extrairDadosItem(r)
        local statusAE, qtdAE, craftavel, filtroAE = checarItemAE2(itemId, qtdReal)

        table.insert(faltando, {
          count = qtdReal,
          name = tostring(r.displayName or itemId or "Item"),
          statusAE = statusAE,
          qtdAE = qtdAE,
          craftavel = craftavel,
          filtroAE = filtroAE
        })
      end
    end
  end

  return faltando
end

-- Cabecalho da Tela Principal (com Abas BUILD e UPGRADE)
local function desenharHeaderAbas(qtdBuild, qtdUpgrade)
  preencherCaixa(1, 1, w, 3, TEMA.header)
  preencherCaixa(1, 4, w, 1, TEMA.headerFaixa)

  local nomeColonia = (colony.getColonyName and colony.getColonyName()) or "PAINEL DA COLONIA"
  escrever(2, 2, nomeColonia:upper(), TEMA.headerTxt, TEMA.header)

  local txtBuild = " BUILD (" .. qtdBuild .. ") "
  local txtUpgrade = " UPGRADE (" .. qtdUpgrade .. ") "

  local xBuild = 2
  local xUpgrade = xBuild + #txtBuild + 2

  areaAbaBuild = { x1 = xBuild, x2 = xBuild + #txtBuild - 1, y1 = 5, y2 = 7 }
  areaAbaUpgrade = { x1 = xUpgrade, x2 = xUpgrade + #txtUpgrade - 1, y1 = 5, y2 = 7 }

  preencherCaixa(1, 5, w, 3, TEMA.bg)

  local corFundoBuild = (abaAtual == "BUILD") and TEMA.tabBuild or TEMA.tabInativa
  local corTextoBuild = (abaAtual == "BUILD") and TEMA.tabBuildTxt or TEMA.tabInativaTxt
  preencherCaixa(xBuild, 5, #txtBuild, 3, corFundoBuild)
  escreverCentralizado(xBuild, 6, #txtBuild, txtBuild:gsub("^%s+", ""):gsub("%s+$", ""), corTextoBuild, corFundoBuild)

  local corFundoUpg = (abaAtual == "UPGRADE") and TEMA.tabUpgrade or TEMA.tabInativa
  local corTextoUpg = (abaAtual == "UPGRADE") and TEMA.tabUpgradeTxt or TEMA.tabInativaTxt
  preencherCaixa(xUpgrade, 5, #txtUpgrade, 3, corFundoUpg)
  escreverCentralizado(xUpgrade, 6, #txtUpgrade, txtUpgrade:gsub("^%s+", ""):gsub("%s+$", ""), corTextoUpg, corFundoUpg)
end

-- Cabecalho da Tela de Detalhes (com botao VOLTAR)
local function desenharHeaderDetalhe(titulo)
  preencherCaixa(1, 1, w, 3, TEMA.header)
  preencherCaixa(1, 4, w, 1, TEMA.headerFaixa)

  local maxTit = w - 11
  if #titulo > maxTit then
    titulo = titulo:sub(1, maxTit - 2) .. ".."
  end
  escrever(2, 2, titulo, TEMA.headerTxt, TEMA.header)

  areaVoltar = { x1 = w - 8, x2 = w, y1 = 1, y2 = 3 }
  preencherCaixa(w - 8, 1, 9, 3, TEMA.btnVoltar)
  escreverCentralizado(w - 8, 2, 9, "VOLTAR", TEMA.btnVoltarTxt, TEMA.btnVoltar)
end

-- TELA 1: Lista de obras nas abas BUILD / UPGRADE
local function desenharTelaAbas(limpar)
  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)

  if limpar then
    monitor.setBackgroundColor(TEMA.bg)
    monitor.clear()
  end

  desenharHeaderAbas(qtdBuild, qtdUpgrade)
  cardsClicaveis = {}

  local corFaixa = (abaAtual == "BUILD") and TEMA.cardFaixaBuild or TEMA.cardFaixaUpgrade

  local y = 9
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

        -- Corpo do card
        preencherCaixa(2, y, cardLarg, 2, TEMA.card)
        -- Faixa de destaque a esquerda (indica BUILD/UPGRADE)
        preencherCaixa(2, y, 1, 2, corFaixa)

        local badge = " NV " .. nivel .. " "
        preencherCaixa(2 + cardLarg - #badge, y, #badge, 1, corFaixa)
        escrever(2 + cardLarg - #badge, y, badge, TEMA.badgeTxt, corFaixa)

        local maxNome = cardLarg - #badge - 3
        if #nome > maxNome then
          nome = nome:sub(1, maxNome - 2) .. ".."
        end
        escrever(4, y, nome, TEMA.cardTitulo, TEMA.card)

        if obra.isClaimed then
          local faseTraduzida = traduzirEstagio(obra.stage)
          escrever(4, y + 1, "> " .. faseTraduzida, TEMA.cardSub, TEMA.card)
        else
          escrever(4, y + 1, "> Aguardando builder", TEMA.cardSubEspera, TEMA.card)
        end

        y = y + 3
      end
    end
  end

  if y < h then
    preencherCaixa(1, y, w, h - y, TEMA.bg)
  end

  if not encontrou then
    local msg = "Nenhuma obra de " .. abaAtual .. " na fila"
    escreverCentralizado(1, math.floor(h / 2), w, msg, TEMA.textoMuted, TEMA.bg)
  end

  if ocultas > 0 then
    desenharFooter("Toque na obra  |  +" .. ocultas .. " abaixo")
  else
    desenharFooter("Toque em uma obra para abrir")
  end
end

-- TELA 2: Detalhes da Obra Clicada + Botoes AE2
local function desenharTelaDetalhe(limpar)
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

  if limpar then
    monitor.setBackgroundColor(TEMA.bg)
    monitor.clear()
  end

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  areaEnviarTudo = {}
  areaCraftarTudo = {}
  botoesAcaoItem = {}

  -- CASO 1: Obra SEM Builder atribuido
  if not obraSelecionada.isClaimed then
    preencherCaixa(1, 5, w, h - 5, TEMA.bg)
    local boxLarg = w - 4
    local boxY = math.floor(h / 2) - 2
    preencherCaixa(3, boxY, boxLarg, 5, TEMA.card)
    preencherCaixa(3, boxY, 1, 5, TEMA.cardSubEspera)

    local tituloAviso = "AGUARDANDO BUILDER"
    escreverCentralizado(3, boxY + 1, boxLarg, tituloAviso, TEMA.cardSubEspera, TEMA.card)

    local msg1 = "Nenhum builder esta trabalhando nesta obra."
    if #msg1 > boxLarg - 2 then
      msg1 = "Nenhum builder atribuido!"
    end
    escreverCentralizado(3, boxY + 3, boxLarg, msg1, TEMA.texto, TEMA.card)

    desenharFooter("Toque em VOLTAR para retornar")
    return
  end

  -- CASO 2: Obra COM Builder trabalhando
  local faltando = obterItensFaltandoObra(obraSelecionada.id)

  -- Limpa area superior (status + botoes) - cobre ate a linha de baixo do botao (btnY+2 = 10)
  preencherCaixa(1, 5, w, 6, TEMA.bg)

  local faseTraduzida = traduzirEstagio(obraSelecionada.stage)
  escrever(2, 5, "Builder: " .. faseTraduzida, TEMA.ok, TEMA.bg)

  if mensagemAcao then
    local msg = mensagemAcao:sub(1, w - 2)
    escrever(2, 6, msg, corMensagemAcao, TEMA.bg)
  end

  local temCraftavel = false
  for _, it in ipairs(faltando) do
    if (it.count - it.qtdAE) > 0 and it.craftavel then
      temCraftavel = true
      break
    end
  end

  -- Botoes "TUDO" centralizados, lado a lado, com espaco do cabecalho e da tabela
  if #faltando > 0 then
    local txtBtnEnv = "ENVIAR TUDO"
    local txtBtnCraft = "CRAFT TUDO"
    local GAP = 2
    local PAD = 3

    local btnEnvLarg = #txtBtnEnv + PAD * 2
    local btnCraftLarg = temCraftavel and (#txtBtnCraft + PAD * 2) or 0
    local totalLarg = btnEnvLarg + (temCraftavel and (btnCraftLarg + GAP) or 0)

    local xInicio = math.max(math.floor((w - totalLarg) / 2) + 1, 2)
    local btnY = 8

    areaEnviarTudo = { x1 = xInicio, x2 = xInicio + btnEnvLarg - 1, y1 = btnY, y2 = btnY + 2 }
    preencherCaixa(xInicio, btnY, btnEnvLarg, 3, TEMA.btnEnviar)
    escreverCentralizado(xInicio, btnY + 1, btnEnvLarg, txtBtnEnv, TEMA.btnEnviarTxt, TEMA.btnEnviar)

    if temCraftavel then
      local xCraft = xInicio + btnEnvLarg + GAP
      areaCraftarTudo = { x1 = xCraft, x2 = xCraft + btnCraftLarg - 1, y1 = btnY, y2 = btnY + 2 }
      preencherCaixa(xCraft, btnY, btnCraftLarg, 3, TEMA.btnCraft)
      escreverCentralizado(xCraft, btnY + 1, btnCraftLarg, txtBtnCraft, TEMA.btnCraftTxt, TEMA.btnCraft)
    end
  end

  -- Cabecalho da tabela e separador (com respiro abaixo dos botoes)
  local colAE = w - 14
  local colAcao = w - 6

  preencherCaixa(1, 12, w, 1, TEMA.bg)
  escrever(2, 12, "QTD", TEMA.colHeader, TEMA.bg)
  escrever(8, 12, "ITEM SOLICITADO", TEMA.colHeader, TEMA.bg)
  escrever(colAE, 12, "AE2", TEMA.colHeader, TEMA.bg)
  escrever(colAcao, 12, "ACAO", TEMA.colHeader, TEMA.bg)
  preencherCaixa(1, 13, w, 1, TEMA.divisor)

  if #faltando == 0 then
    preencherCaixa(1, 14, w, h - 14, TEMA.bg)
    escrever(2, 15, "Nenhum material pendente no momento!", TEMA.ok, TEMA.bg)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 14
  local zebra = 0
  for _, req in ipairs(faltando) do
    if linha > h - 1 then
      preencherCaixa(1, h, w, 1, TEMA.footerBg)
      escrever(2, h, "... e mais " .. (#faltando - zebra) .. " itens ocultos", TEMA.footerTxt, TEMA.footerBg)
      break
    end

    local corLinha = (zebra % 2 == 0) and TEMA.linhaZebraA or TEMA.linhaZebraB
    preencherCaixa(1, linha, w, 1, corLinha)
    zebra = zebra + 1

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE - 9
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, TEMA.ok, corLinha)
    escrever(8, linha, item, TEMA.texto, corLinha)

    local txtStatus, corStatus
    if req.statusAE == "OK" then
      txtStatus = "OK (" .. req.qtdAE .. ")"
      corStatus = TEMA.ok
    elseif req.statusAE == "PARCIAL" then
      txtStatus = "TEM " .. req.qtdAE
      corStatus = TEMA.parcial
    elseif req.statusAE == "CRAFT" then
      txtStatus = "CRAFT"
      corStatus = TEMA.craft
    else
      txtStatus = "S/PAT"
      corStatus = TEMA.semPat
    end
    escrever(colAE, linha, txtStatus, corStatus, corLinha)

    if req.qtdAE > 0 then
      local txtAcao = " ENVIAR "
      preencherCaixa(colAcao, linha, #txtAcao, 1, TEMA.btnEnviar)
      escrever(colAcao, linha, txtAcao, TEMA.btnEnviarTxt, TEMA.btnEnviar)
      table.insert(botoesAcaoItem, {
        x1 = colAcao,
        x2 = colAcao + #txtAcao - 1,
        y1 = linha,
        y2 = linha,
        tipo = "ENVIAR",
        item = req
      })
    elseif req.craftavel then
      local txtAcao = " CRAFT  "
      preencherCaixa(colAcao, linha, #txtAcao, 1, TEMA.btnCraft)
      escrever(colAcao, linha, txtAcao, TEMA.btnCraftTxt, TEMA.btnCraft)
      table.insert(botoesAcaoItem, {
        x1 = colAcao,
        x2 = colAcao + #txtAcao - 1,
        y1 = linha,
        y2 = linha,
        tipo = "CRAFT",
        item = req
      })
    else
      escrever(colAcao + 2, linha, "--", TEMA.textoMuted, corLinha)
    end

    linha = linha + 1
  end

  if linha < h then
    preencherCaixa(1, linha, w, h - linha, TEMA.bg)
  end

  if linha <= h - 1 then
    desenharFooter("Toque em ENVIAR, CRAFT ou TUDO")
  end
end

-- Funcao central de renderizacao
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
    local tx = tonumber(p2)
    local ty = tonumber(p3)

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
            mensagemAcao = nil
            telaAtual = "DETALHE"
            renderizar(true)
            break
          end
        end
      end

    elseif telaAtual == "DETALHE" then
      if clicouEm(tx, ty, areaVoltar) then
        obraSelecionada = nil
        mensagemAcao = nil
        telaAtual = "ABAS"
        renderizar(true)
      elseif clicouEm(tx, ty, areaEnviarTudo) then
        local faltandoAtual = obterItensFaltandoObra(obraSelecionada.id)
        local okEnv, msg = exportarTodosItens(faltandoAtual)
        mensagemAcao = msg
        corMensagemAcao = okEnv and TEMA.ok or TEMA.semPat
        renderizar(false)
      elseif clicouEm(tx, ty, areaCraftarTudo) then
        local faltandoAtual = obterItensFaltandoObra(obraSelecionada.id)
        local okCraft, msg = craftarTodosItens(faltandoAtual)
        mensagemAcao = msg
        corMensagemAcao = okCraft and TEMA.craft or TEMA.semPat
        renderizar(false)
      else
        for _, btn in ipairs(botoesAcaoItem) do
          if clicouEm(tx, ty, btn) then
            if btn.tipo == "ENVIAR" then
              local okEnv, msg = exportarItemUnico(btn.item)
              mensagemAcao = msg
              corMensagemAcao = okEnv and TEMA.ok or TEMA.semPat
            elseif btn.tipo == "CRAFT" then
              local okCraft, msg = craftarItemUnico(btn.item)
              mensagemAcao = msg
              corMensagemAcao = okCraft and TEMA.craft or TEMA.semPat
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
