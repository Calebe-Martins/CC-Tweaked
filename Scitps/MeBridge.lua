-- painel_colonia-v6.lua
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

-- Lado onde o bau de teste esta encostado no ME Bridge ("up", "down", "north", "south", "east", "west")
local LADO_BAU = "up"

-- 3. Configuracao do Monitor 5x5
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local paginaDetalhe = 1
local mensagemAcao = nil

-- Guarda as areas clicaveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local areaPagAnt = {}
local areaPagProx = {}
local cardsClicaveis = {}
local botoesItem = {}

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

-- Extrai o ID tecnico do item da tabela do Colony Integrator (suporta MC 1.20 e 1.21+)
local function obterItemId(recurso)
  if type(recurso.item) == "table" then
    if recurso.item.id then return recurso.item.id end
    if recurso.item.name then return recurso.item.name end
  elseif type(recurso.item) == "string" then
    return recurso.item
  end
  if recurso.id and type(recurso.id) == "string" then return recurso.id end
  if recurso.name and type(recurso.name) == "string" then return recurso.name end
  return nil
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
          local fase = tostring(obra.stage or "EM ANDAMENTO")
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

-- Checa status de um item no ME Bridge
local function checarStatusAE2(itemId, qtdFalta)
  if not itemId then return "S/ID", 0 end
  local ok, noEstoque = pcall(me.getItem, { name = itemId })
  local qtdAE = (ok and noEstoque and noEstoque.amount) or 0

  if qtdAE >= qtdFalta then
    return "OK", qtdAE
  elseif qtdAE > 0 then
    return "PARCIAL", qtdAE
  end

  local okCraft, craftavel = pcall(me.isCraftable, { name = itemId })
  if okCraft and craftavel then
    return "CRAFT", 0
  end

  return "S/PAT", 0
end

-- Exporta um unico item disponivel para o bau
local function exportarItemUnico(item)
  if not item or not item.itemId or item.qtdAE <= 0 then
    return "Item indisponivel no AE2."
  end

  local qtdParaEnviar = math.min(item.qtdAE, item.count)
  local ok, enviados = pcall(me.exportItem, { name = item.itemId, count = qtdParaEnviar }, LADO_BAU)

  if ok and enviados and enviados > 0 then
    return string.format("Enviado: %dx %s", enviados, item.name)
  else
    return "Falha ao exportar (bau cheio?)"
  end
end

-- Exporta todos os itens disponiveis da lista para o bau
local function exportarTodosDisponiveis(lista)
  local tiposEnviados = 0
  local totalUnidades = 0

  for _, item in ipairs(lista) do
    if item.itemId and item.qtdAE > 0 then
      local qtdParaEnviar = math.min(item.qtdAE, item.count)
      local ok, enviados = pcall(me.exportItem, { name = item.itemId, count = qtdParaEnviar }, LADO_BAU)
      if ok and enviados and enviados > 0 then
        tiposEnviados = tiposEnviados + 1
        totalUnidades = totalUnidades + enviados
      end
    end
  end

  if tiposEnviados > 0 then
    return string.format("Enviados %d itens (%d un.)", tiposEnviados, totalUnidades)
  else
    return "Nada disponivel no AE2."
  end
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
  areaPagAnt = {}
  areaPagProx = {}
  botoesItem = {}

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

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
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraSelecionada.id)
  local faltando = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local falta = nec - (disp + entr)

      if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
        local qtdFalta = math.max(falta, 1)
        local itemId = obterItemId(r)
        local statusAE, qtdAE = checarStatusAE2(itemId, qtdFalta)

        table.insert(faltando, {
          count = qtdFalta,
          name = tostring(r.displayName or "Item"),
          itemId = itemId,
          statusAE = statusAE,
          qtdAE = qtdAE
        })
      end
    end
  end

  -- Area superior (linhas 4 a 6): Info na esquerda + Botao [ ENVIAR TUDO ] de 3 linhas na direita
  local txtBtnTudo = " ENVIAR TUDO "
  local larguraBtnTudo = #txtBtnTudo
  local bxTudo = w - larguraBtnTudo
  local larguraEsquerda = bxTudo - 2

  preencherCaixa(1, 4, larguraEsquerda + 1, 3, colors.black)

  local fase = tostring(obraSelecionada.stage or "EM ANDAMENTO")
  local linhaInfo1 = "Builder ativo: " .. fase
  if #linhaInfo1 > larguraEsquerda then
    linhaInfo1 = linhaInfo1:sub(1, larguraEsquerda - 2) .. ".."
  end
  escrever(2, 4, linhaInfo1, colors.lime, colors.black)

  if mensagemAcao then
    local msgCurta = mensagemAcao
    if #msgCurta > larguraEsquerda then
      msgCurta = msgCurta:sub(1, larguraEsquerda - 2) .. ".."
    end
    escrever(2, 6, msgCurta, colors.cyan, colors.black)
  else
    escrever(2, 6, "Bau destino: " .. LADO_BAU:upper(), colors.lightGray, colors.black)
  end

  if #faltando > 0 then
    areaEnviarTudo = { x1 = bxTudo, x2 = w - 1, y1 = 4, y2 = 6 }
    preencherCaixa(bxTudo, 4, larguraBtnTudo, 3, colors.green)
    escrever(bxTudo, 5, txtBtnTudo, colors.white, colors.green)
  else
    preencherCaixa(bxTudo, 4, larguraBtnTudo, 3, colors.black)
  end

  -- Cabecalho da tabela (linhas 8 e 9)
  local colAE2 = w - 14
  local colAcao = w - 7

  preencherCaixa(1, 7, w, 3, colors.black)
  escrever(2, 8, "QTD", colors.yellow)
  escrever(8, 8, "ITEM SOLICITADO", colors.yellow)
  escrever(colAE2, 8, "AE2", colors.yellow)
  escrever(colAcao, 8, "ACAO", colors.yellow)
  escrever(1, 9, string.rep("-", w), colors.gray)

  local inicioY = 10
  local linhasDisponiveis = h - inicioY - 1

  if #faltando == 0 then
    preencherCaixa(1, inicioY, w, linhasDisponiveis + 1, colors.black)
    escrever(2, inicioY + 1, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  -- Paginacao
  local totalPaginas = math.max(1, math.ceil(#faltando / linhasDisponiveis))
  if paginaDetalhe > totalPaginas then paginaDetalhe = totalPaginas end
  local idxInicio = (paginaDetalhe - 1) * linhasDisponiveis + 1
  local idxFim = math.min(#faltando, idxInicio + linhasDisponiveis - 1)

  local linha = inicioY
  for i = idxInicio, idxFim do
    local req = faltando[i]
    preencherCaixa(1, linha, w, 1, colors.black)

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE2 - 10
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    local corSt = colors.red
    if req.statusAE == "OK" then
      corSt = colors.lime
    elseif req.statusAE == "PARCIAL" then
      corSt = colors.yellow
    elseif req.statusAE == "CRAFT" then
      corSt = colors.cyan
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)
    escrever(colAE2, linha, req.statusAE, corSt)

    if req.qtdAE > 0 then
      local txtBtnItem = "ENVIAR"
      preencherCaixa(colAcao, linha, #txtBtnItem, 1, colors.blue)
      escrever(colAcao, linha, txtBtnItem, colors.white, colors.blue)
      table.insert(botoesItem, {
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

  if linha <= h - 1 then
    preencherCaixa(1, linha, w, h - linha, colors.black)
  end

  desenharFooter(string.format("Pag %d/%d | ENVIAR ou ENVIAR TUDO", paginaDetalhe, totalPaginas))
  if paginaDetalhe > 1 then
    areaPagAnt = { x1 = w - 9, x2 = w - 6, y1 = h, y2 = h }
    escrever(w - 9, h, " < ", colors.white, colors.blue)
  end
  if paginaDetalhe < totalPaginas then
    areaPagProx = { x1 = w - 4, x2 = w - 1, y1 = h, y2 = h }
    escrever(w - 4, h, " > ", colors.white, colors.blue)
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
            paginaDetalhe = 1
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
        local okRes, recursos = pcall(colony.getWorkOrderResources, obraSelecionada.id)
        local listaAtual = {}
        if okRes and type(recursos) == "table" then
          for _, r in ipairs(recursos) do
            local nec = r.needs or 0
            local disp = r.available or 0
            local entr = r.delivering or 0
            local falta = nec - (disp + entr)
            if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
              local qtdFalta = math.max(falta, 1)
              local itemId = obterItemId(r)
              local statusAE, qtdAE = checarStatusAE2(itemId, qtdFalta)
              table.insert(listaAtual, {
                count = qtdFalta,
                name = tostring(r.displayName or "Item"),
                itemId = itemId,
                statusAE = statusAE,
                qtdAE = qtdAE
              })
            end
          end
        end
        mensagemAcao = exportarTodosDisponiveis(listaAtual)
        renderizar(false)

      elseif clicouEm(tx, ty, areaPagAnt) then
        paginaDetalhe = paginaDetalhe - 1
        renderizar(false)

      elseif clicouEm(tx, ty, areaPagProx) then
        paginaDetalhe = paginaDetalhe + 1
        renderizar(false)

      else
        for _, btn in ipairs(botoesItem) do
          if clicouEm(tx, ty, btn) then
            mensagemAcao = exportarItemUnico(btn.item)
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
