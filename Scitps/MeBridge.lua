-- 1. Busca os periféricos
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- 2. Valida cada periférico antes de iniciar o programa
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

-- Lado onde o bau de teste (ou Postbox/Stash) esta encostado no ME Bridge
local LADO_BAU = "up"

-- 3. Configuração do Monitor 5x5
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegação
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local mensagemAcao = nil
local corMensagemAcao = colors.lime

-- Guarda as áreas clicáveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local cardsClicaveis = {}
local botoesItens = {}

-- Helper para preencher blocos de cor
local function preencherCaixa(x, y, larg, alt, cor)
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

-- Helper para verificar clique dentro de uma área
local function clicouEm(tx, ty, area)
  return area and area.x1 and tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

-- Traduz os estagios tecnicos do MineColonies para portugues
local function traduzirEstagio(stage)
  local s = tostring(stage or ""):upper()
  if s == "" or s == "NIL" then return "Em andamento" end
  if s:find("SOLID") then return "Nivelando" end
  if s:find("DECORATE") then return "Decorando" end
  if s:find("CLEAR") then return "Limpando terreno" end
  if s:find("STRUCTURE") or s:find("BUILD") then return "Construindo" end
  if s:find("REMOVE") or s:find("DESTROY") then return "Demolindo" end
  if s:find("ENTIT") then return "Finalizando" end
  return tostring(stage)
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

-- Extrai o filtro tecnico do item (name + nbt se existir) para o ME Bridge
local function criarFiltroItem(recurso)
  local itemId = nil
  local itemNbt = nil

  if type(recurso.item) == "table" then
    itemId = recurso.item.name or recurso.item.id
    itemNbt = recurso.item.nbt or recurso.item.fingerprint
  elseif type(recurso.item) == "string" then
    itemId = recurso.item
  else
    itemId = recurso.name or recurso.id
  end

  if not itemId or itemId == "" then
    return nil
  end

  local filtro = { name = itemId }
  if itemNbt and itemNbt ~= "" then
    filtro.nbt = itemNbt
  end
  return filtro
end

-- Consulta o ME Bridge (suporta campo 'count' do MC 1.21.1 e 'amount' legado)
local function checarStatusAE2(filtro, qtdFalta)
  if not filtro then return "S/PAT", 0 end

  local okGet, noEstoque = pcall(me.getItem, filtro)
  local qtdAE = 0
  if okGet and type(noEstoque) == "table" then
    qtdAE = noEstoque.count or noEstoque.amount or 0
  end

  -- Fallback: se buscou com NBT e deu 0, tenta sem NBT caso seja item comum
  if qtdAE == 0 and filtro.nbt then
    local okFallback, estSemNbt = pcall(me.getItem, { name = filtro.name })
    if okFallback and type(estSemNbt) == "table" then
      qtdAE = estSemNbt.count or estSemNbt.amount or 0
    end
  end

  if qtdAE >= qtdFalta then
    return "OK", qtdAE
  elseif qtdAE > 0 then
    return "PARCIAL", qtdAE
  elseif me.isCrafting and me.isCrafting(filtro) then
    return "CRAFTING", 0
  elseif me.isCraftable and me.isCraftable(filtro) then
    return "CRAFT", 0
  else
    return "S/PAT", 0
  end
end

-- Exporta um unico item para o bau encostado no ME Bridge
local function exportarItemUnico(itemObj)
  if not itemObj.filtro or itemObj.qtdAE <= 0 then
    mensagemAcao = "Item indisponivel no AE2!"
    corMensagemAcao = colors.red
    return
  end

  local qtdEnviar = math.min(itemObj.qtdAE, itemObj.count)
  local filtroEnvio = { name = itemObj.filtro.name, count = qtdEnviar }
  if itemObj.filtro.nbt then
    filtroEnvio.nbt = itemObj.filtro.nbt
  end

  local okExp, exportados = pcall(me.exportItem, filtroEnvio, LADO_BAU)
  if okExp and type(exportados) == "number" and exportados > 0 then
    mensagemAcao = string.format("Enviado: %dx %s", exportados, itemObj.name)
    corMensagemAcao = colors.lime
  else
    mensagemAcao = "Falha ao exportar (bau cheio?)"
    corMensagemAcao = colors.red
  end
end

-- Exporta todos os itens disponiveis da obra de uma vez
local function exportarTodosItens(listaFaltando)
  local tiposEnviados = 0
  local totalUnidades = 0

  for _, itemObj in ipairs(listaFaltando) do
    if itemObj.filtro and itemObj.qtdAE > 0 then
      local qtdEnviar = math.min(itemObj.qtdAE, itemObj.count)
      local filtroEnvio = { name = itemObj.filtro.name, count = qtdEnviar }
      if itemObj.filtro.nbt then
        filtroEnvio.nbt = itemObj.filtro.nbt
      end

      local okExp, exportados = pcall(me.exportItem, filtroEnvio, LADO_BAU)
      if okExp and type(exportados) == "number" and exportados > 0 then
        tiposEnviados = tiposEnviados + 1
        totalUnidades = totalUnidades + exportados
      end
    end
  end

  if tiposEnviados > 0 then
    mensagemAcao = string.format("Enviados %d tipos (%d itens)!", tiposEnviados, totalUnidades)
    corMensagemAcao = colors.lime
  else
    mensagemAcao = "Nenhum item no AE2 para enviar."
    corMensagemAcao = colors.orange
  end
end

-- Barra inferior padrão
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
end

-- Cabeçalho da Tela Principal (com Abas BUILD e UPGRADE)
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

-- Cabeçalho da Tela de Detalhes (com botão VOLTAR)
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
          local fase = traduzirEstagio(obra.stage)
          escrever(3, y + 1, "> Em obra (" .. fase .. ") [Ver]", colors.yellow, colors.gray)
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

-- Coleta lista atualizada de itens faltantes com status do AE2 (oculta itens em entrega)
local function obterItensFaltandoObra(obraId)
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraId)
  local faltando = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local statusColonia = tostring(r.status or ""):upper()
      local falta = nec - (disp + entr)

      -- Ignora completamente itens que ja estao em entrega ou disponiveis na colonia
      local emEntrega = (entr > 0) or (statusColonia == "DELIVERING") or (statusColonia == "HAVE")

      if not emEntrega and (falta > 0 or statusColonia == "DONT_HAVE" or statusColonia == "NEED_MORE") then
        local qtdReal = math.max(falta, 1)
        local filtro = criarFiltroItem(r)
        local statusAE, qtdAE = checarStatusAE2(filtro, qtdReal)

        table.insert(faltando, {
          count = qtdReal,
          name = tostring(r.displayName or "Item"),
          filtro = filtro,
          statusAE = statusAE,
          qtdAE = qtdAE
        })
      end
    end
  end

  return faltando
end

-- TELA 2: Detalhes da Obra Clicada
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

  areaEnviarTudo = {}
  botoesItens = {}

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  -- CASO 1: Obra SEM Builder atribuído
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

  -- Limpa faixa superior (linhas 4 a 6) antes de desenhar texto + botao
  preencherCaixa(1, 4, w, 3, colors.black)

  local txtBtnTudo = " ENVIAR TUDO "
  local bxTudo = w - #txtBtnTudo
  local maxTextoEsquerda = w - 2

  if #faltando > 0 then
    areaEnviarTudo = { x1 = bxTudo, x2 = w - 1, y1 = 4, y2 = 6 }
    preencherCaixa(bxTudo, 4, #txtBtnTudo, 3, colors.green)
    escrever(bxTudo, 5, txtBtnTudo, colors.white, colors.green)
    maxTextoEsquerda = bxTudo - 3
  end

  local textoInfo = mensagemAcao or ("Builder: " .. traduzirEstagio(obraSelecionada.stage))
  local corInfo = mensagemAcao and corMensagemAcao or colors.lime
  if #textoInfo > maxTextoEsquerda then
    textoInfo = textoInfo:sub(1, maxTextoEsquerda - 2) .. ".."
  end
  escrever(2, 5, textoInfo, corInfo, colors.black)

  -- Posições das colunas
  local colAE = w - 16
  local colAcao = w - 7

  escrever(2, 7, "QTD", colors.yellow)
  escrever(8, 7, "ITEM SOLICITADO", colors.yellow)
  escrever(colAE, 7, "AE2", colors.yellow)
  escrever(colAcao, 7, "ACAO", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  -- Limpa area da lista (linha 9 ate h-1)
  preencherCaixa(1, 9, w, h - 9, colors.black)

  if #faltando == 0 then
    escrever(2, 10, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 9
  for _, req in ipairs(faltando) do
    if linha > h - 1 then
      desenharFooter("... e mais " .. (#faltando - (linha - 9)) .. " itens ocultos")
      return
    end

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE - 9
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)

    -- Coluna Status AE2
    local corSt = colors.red
    if req.statusAE == "OK" then corSt = colors.lime
    elseif req.statusAE == "PARCIAL" or req.statusAE == "CRAFTING" then corSt = colors.yellow
    elseif req.statusAE == "CRAFT" then corSt = colors.cyan end
    escrever(colAE, linha, req.statusAE, corSt)

    -- Coluna Botao Individual [ENVIAR]
    if req.qtdAE > 0 then
      local txtBtnItem = "ENVIAR"
      escrever(colAcao, linha, txtBtnItem, colors.black, colors.lime)
      table.insert(botoesItens, {
        x1 = colAcao,
        x2 = colAcao + #txtBtnItem - 1,
        y1 = linha,
        y2 = linha,
        item = req
      })
    else
      escrever(colAcao + 2, linha, "--", colors.gray)
    end

    linha = linha + 1
  end

  desenharFooter("Toque em ENVIAR ou ENVIAR TUDO")
end

-- Função central de renderização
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

    if tx and ty then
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
          local listaAtual = obterItensFaltandoObra(obraSelecionada.id)
          exportarTodosItens(listaAtual)
          renderizar(false)
        else
          for _, btn in ipairs(botoesItens) do
            if clicouEm(tx, ty, btn) then
              exportarItemUnico(btn.item)
              renderizar(false)
              break
            end
          end
        end
      end
    end

  elseif event == "timer" and p1 == timerId then
    renderizar(false)
    timerId = os.startTimer(5)
  end
end
