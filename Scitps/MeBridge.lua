-- v15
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

-- 3. Configuracao do Monitor 5x5
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local mensagemAcao = nil
local corMensagemAcao = colors.lime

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
  monitor.setBackgroundColor(colors.black)
  monitor.setTextColor(colors.white)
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
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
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

-- Cabecalho da Tela de Detalhes (com botao VOLTAR)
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

-- TELA 1: Lista de obras nas abas BUILD / UPGRADE
local function desenharTelaAbas(limpar)
  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)

  if limpar then
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
  end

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
          local faseTraduzida = traduzirEstagio(obra.stage)
          escrever(3, y + 1, "> " .. faseTraduzida .. " [Ver]", colors.yellow, colors.gray)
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
    monitor.setBackgroundColor(colors.black)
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

  -- CASO 2: Obra COM Builder trabalhando
  local faltando = obterItensFaltandoObra(obraSelecionada.id)

  local txtBtnEnv = " ENVIAR TUDO "
  local btnEnvLarg = #txtBtnEnv
  local btnEnvX = w - btnEnvLarg

  local txtBtnCraft = " CRAFT TUDO "
  local btnCraftLarg = #txtBtnCraft
  local btnCraftX = btnEnvX - btnCraftLarg - 1

  -- Limpa area superior (linhas 4 a 6)
  preencherCaixa(1, 4, w, 3, colors.black)

  local temCraftavel = false
  for _, it in ipairs(faltando) do
    if (it.count - it.qtdAE) > 0 and it.craftavel then
      temCraftavel = true
      break
    end
  end

  local limiteTextoX = w - 2

  if #faltando > 0 then
    areaEnviarTudo = { x1 = btnEnvX, x2 = w - 1, y1 = 4, y2 = 6 }
    preencherCaixa(btnEnvX, 4, btnEnvLarg, 3, colors.green)
    escrever(btnEnvX, 5, txtBtnEnv, colors.white, colors.green)
    limiteTextoX = btnEnvX - 3

    if temCraftavel and btnCraftX > 18 then
      areaCraftarTudo = { x1 = btnCraftX, x2 = btnCraftX + btnCraftLarg - 1, y1 = 4, y2 = 6 }
      preencherCaixa(btnCraftX, 4, btnCraftLarg, 3, colors.cyan)
      escrever(btnCraftX, 5, txtBtnCraft, colors.black, colors.cyan)
      limiteTextoX = btnCraftX - 3
    end
  end

  -- Area de texto a esquerda dos botoes
  local maxMsgLarg = math.max(limiteTextoX, 10)
  local faseTraduzida = traduzirEstagio(obraSelecionada.stage)
  escrever(2, 4, "Builder: " .. faseTraduzida, colors.lime, colors.black)

  if mensagemAcao then
    local msg1 = mensagemAcao:sub(1, maxMsgLarg)
    local msg2 = (#mensagemAcao > maxMsgLarg) and mensagemAcao:sub(maxMsgLarg + 1, maxMsgLarg * 2) or ""
    escrever(2, 5, msg1, corMensagemAcao, colors.black)
    if msg2 ~= "" then
      escrever(2, 6, msg2, corMensagemAcao, colors.black)
    end
  end

  -- Cabecalho da tabela na linha 7 e separador na linha 8
  local colAE = w - 14
  local colAcao = w - 6

  preencherCaixa(1, 7, w, 1, colors.black)
  escrever(2, 7, "QTD", colors.yellow)
  escrever(8, 7, "ITEM SOLICITADO", colors.yellow)
  escrever(colAE, 7, "AE2", colors.yellow)
  escrever(colAcao, 7, "ACAO", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  if #faltando == 0 then
    preencherCaixa(1, 9, w, h - 9, colors.black)
    escrever(2, 10, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 9
  for _, req in ipairs(faltando) do
    if linha > h - 1 then
      preencherCaixa(1, h, w, 1, colors.gray)
      escrever(2, h, "... e mais " .. (#faltando - (linha - 9)) .. " itens ocultos", colors.lightGray, colors.gray)
      break
    end

    preencherCaixa(1, linha, w, 1, colors.black)

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE - 9
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)

    local txtStatus, corStatus
    if req.statusAE == "OK" then
      txtStatus = "OK (" .. req.qtdAE .. ")"
      corStatus = colors.lime
    elseif req.statusAE == "PARCIAL" then
      txtStatus = "TEM " .. req.qtdAE
      corStatus = colors.yellow
    elseif req.statusAE == "CRAFT" then
      txtStatus = "CRAFT"
      corStatus = colors.cyan
    else
      txtStatus = "S/PAT"
      corStatus = colors.red
    end
    escrever(colAE, linha, txtStatus, corStatus)

    if req.qtdAE > 0 then
      local txtAcao = "ENVIAR"
      escrever(colAcao, linha, txtAcao, colors.black, colors.lime)
      table.insert(botoesAcaoItem, {
        x1 = colAcao,
        x2 = colAcao + #txtAcao - 1,
        y1 = linha,
        y2 = linha,
        tipo = "ENVIAR",
        item = req
      })
    elseif req.craftavel then
      local txtAcao = "CRAFT "
      escrever(colAcao, linha, txtAcao, colors.black, colors.cyan)
      table.insert(botoesAcaoItem, {
        x1 = colAcao,
        x2 = colAcao + #txtAcao - 1,
        y1 = linha,
        y2 = linha,
        tipo = "CRAFT",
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
        corMensagemAcao = okEnv and colors.lime or colors.red
        renderizar(false)
      elseif clicouEm(tx, ty, areaCraftarTudo) then
        local faltandoAtual = obterItensFaltandoObra(obraSelecionada.id)
        local okCraft, msg = craftarTodosItens(faltandoAtual)
        mensagemAcao = msg
        corMensagemAcao = okCraft and colors.cyan or colors.red
        renderizar(false)
      else
        for _, btn in ipairs(botoesAcaoItem) do
          if clicouEm(tx, ty, btn) then
            if btn.tipo == "ENVIAR" then
              local okEnv, msg = exportarItemUnico(btn.item)
              mensagemAcao = msg
              corMensagemAcao = okEnv and colors.lime or colors.red
            elseif btn.tipo == "CRAFT" then
              local okCraft, msg = craftarItemUnico(btn.item)
              mensagemAcao = msg
              corMensagemAcao = okCraft and colors.cyan or colors.red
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
