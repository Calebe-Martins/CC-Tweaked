--v6
local mon = peripheral.find("monitor")
local ci = peripheral.find("colony_integrator")

if not mon or not ci then
  print("Erro: Monitor ou Colony Integrator nao encontrado!")
  return
end

mon.setTextScale(1)
local w, h = mon.getSize()

-- Estados de navegacao: "MENU", "LISTA", "DETALHE"
local telaAtual = "MENU"
local filtroAtual = "BUILD"
local obraSelecionada = nil
local paginaDetalhe = 1

-- Guarda as areas clicaveis dos cards da lista atual
local cardsClicaveis = {}

-- Coordenadas dos botoes do menu
local btnLargura = math.min(20, w - 4)
local btnAltura = 3
local btnX = math.floor((w - btnLargura) / 2) + 1
local btnBuildY = math.floor(h / 2) - 3
local btnUpgradeY = math.floor(h / 2) + 2

-- Helper para preencher blocos de cor
local function preencherCaixa(x, y, larg, alt, cor)
  mon.setBackgroundColor(cor)
  for linha = 0, alt - 1 do
    mon.setCursorPos(x, y + linha)
    mon.write(string.rep(" ", larg))
  end
end

-- Desenha botao com sombra
local function desenharBotao(x, y, larg, alt, texto, corFundo, corTexto)
  preencherCaixa(x + 1, y + 1, larg, alt, colors.gray)
  preencherCaixa(x, y, larg, alt, corFundo)
  mon.setTextColor(corTexto)
  local textoX = x + math.floor((larg - #texto) / 2)
  local textoY = y + math.floor(alt / 2)
  mon.setCursorPos(textoX, textoY)
  mon.write(texto)
end

-- Barra superior padrao
local function desenharHeader(titulo, mostrarVoltar)
  preencherCaixa(1, 1, w, 3, colors.blue)
  mon.setTextColor(colors.white)
  mon.setCursorPos(2, 2)
  local maxTit = mostrarVoltar and (w - 11) or (w - 2)
  if #titulo > maxTit then
    titulo = titulo:sub(1, maxTit - 2) .. ".."
  end
  mon.write(titulo)

  if mostrarVoltar then
    preencherCaixa(w - 8, 1, 9, 3, colors.red)
    mon.setTextColor(colors.white)
    mon.setCursorPos(w - 6, 2)
    mon.write("VOLTAR")
  end
end

-- Barra inferior padrao
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  mon.setTextColor(colors.lightGray)
  mon.setCursorPos(2, h)
  mon.write(texto)
end

-- Conta quantas obras existem por tipo
local function contarObras()
  local ordens = ci.getWorkOrders() or {}
  local builds, upgrades = 0, 0
  for _, obra in ipairs(ordens) do
    local t = tostring(obra.type or ""):upper()
    if t == "BUILD" then builds = builds + 1
    elseif t == "UPGRADE" then upgrades = upgrades + 1 end
  end
  return builds, upgrades
end

-- TELA 1: Menu Principal
local function desenharMenu(limpar)
  if limpar then
    mon.setBackgroundColor(colors.black)
    mon.clear()
  end

  local nomeColonia = (ci.getColonyName and ci.getColonyName()) or "PAINEL DA COLONIA"
  desenharHeader(nomeColonia:upper(), false)

  local subtitulo = "SELECIONE A CATEGORIA"
  mon.setBackgroundColor(colors.black)
  mon.setTextColor(colors.lightGray)
  mon.setCursorPos(math.floor((w - #subtitulo) / 2) + 1, 5)
  mon.write(subtitulo)

  local qtdBuild, qtdUpgrade = contarObras()

  desenharBotao(btnX, btnBuildY, btnLargura, btnAltura, "BUILD (" .. qtdBuild .. ")", colors.green, colors.white)
  desenharBotao(btnX, btnUpgradeY, btnLargura, btnAltura, "UPGRADE (" .. qtdUpgrade .. ")", colors.cyan, colors.black)

  desenharFooter("Total na fila: " .. (qtdBuild + qtdUpgrade) .. " obras")
end

-- TELA 2: Lista de Obras Clicaveis
local function desenharLista(limpar)
  if limpar then
    mon.setBackgroundColor(colors.black)
    mon.clear()
  end

  desenharHeader("FILA: " .. filtroAtual, true)
  cardsClicaveis = {}

  local ordens = ci.getWorkOrders() or {}
  local y = 5
  local encontrou = false
  local ocultas = 0

  for _, obra in ipairs(ordens) do
    local tipoObra = tostring(obra.type or ""):upper()

    if tipoObra == filtroAtual then
      encontrou = true
      if y + 1 >= h then
        ocultas = ocultas + 1
      else
        local nome = tostring(obra.displayName or "Construcao")
        local nivel = tostring(obra.targetLevel or obra.level or "?")
        local cardLarg = w - 2

        -- Registra area clicavel deste card
        table.insert(cardsClicaveis, {
          y1 = y,
          y2 = y + 1,
          obra = obra
        })

        preencherCaixa(2, y, cardLarg, 2, colors.gray)

        local badge = " NV " .. nivel .. " "
        local corBadge = (filtroAtual == "BUILD") and colors.green or colors.cyan
        local corTxtBadge = (filtroAtual == "BUILD") and colors.white or colors.black
        mon.setBackgroundColor(corBadge)
        mon.setTextColor(corTxtBadge)
        mon.setCursorPos(2 + cardLarg - #badge, y)
        mon.write(badge)

        local maxNome = cardLarg - #badge - 2
        if #nome > maxNome then
          nome = nome:sub(1, maxNome - 2) .. ".."
        end
        mon.setBackgroundColor(colors.gray)
        mon.setTextColor(colors.white)
        mon.setCursorPos(3, y)
        mon.write(nome)

        -- Linha 2: Status real baseado em isClaimed e stage
        mon.setCursorPos(3, y + 1)
        if obra.isClaimed then
          mon.setTextColor(colors.yellow)
          local fase = tostring(obra.stage or "EM ANDAMENTO")
          mon.write("> Em obra (" .. fase .. ") [Ver]")
        else
          mon.setTextColor(colors.orange)
          mon.write("> Aguardando builder [Ver]")
        end

        y = y + 3
      end
    end
  end

  if y < h then
    preencherCaixa(1, y, w, h - y, colors.black)
  end

  if not encontrou then
    local msg = "Nenhuma obra de " .. filtroAtual .. " na fila"
    mon.setBackgroundColor(colors.black)
    mon.setTextColor(colors.gray)
    mon.setCursorPos(math.floor((w - #msg) / 2) + 1, math.floor(h / 2))
    mon.write(msg)
  end

  if ocultas > 0 then
    desenharFooter("Toque na obra | +" .. ocultas .. " abaixo")
  else
    desenharFooter("Toque em uma obra para ver detalhes")
  end
end

-- TELA 3: Detalhes e Materiais Faltando da Obra Clicada
local function desenharDetalhe(limpar)
  if limpar then
    mon.setBackgroundColor(colors.black)
    mon.clear()
  end

  if not obraSelecionada then
    telaAtual = "LISTA"
    desenharLista(true)
    return
  end

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  desenharHeader(nomeObra .. " (Nv." .. tostring(obraSelecionada.targetLevel or "?") .. ")", true)

  -- Bloco de Diagnostico (Por que esta esperando?)
  preencherCaixa(2, 5, w - 2, 2, colors.gray)
  mon.setCursorPos(3, 5)
  if not obraSelecionada.isClaimed then
    mon.setTextColor(colors.red)
    mon.write("MOTIVO: Nenhum Builder atribuido!")
    mon.setCursorPos(3, 6)
    mon.setTextColor(colors.white)
    mon.write("Va na cabana/bloco e clique em Build.")
  else
    mon.setTextColor(colors.yellow)
    local fase = tostring(obraSelecionada.stage or "ATIVA")
    mon.write("STATUS: Builder ativo (" .. fase .. ")")
    mon.setCursorPos(3, 6)
    mon.setTextColor(colors.lightGray)
    if obraSelecionada.builderHome and obraSelecionada.builderHome.pos then
      local p = obraSelecionada.builderHome.pos
      mon.write(string.format("Builder Hut: %d, %d, %d", p.x, p.y, p.z))
    else
      mon.write("Aguardando entrega de materiais:")
    end
  end

  -- Busca recursos faltando via getWorkOrderResources(id)
  local ok, recursos = pcall(ci.getWorkOrderResources, obraSelecionada.id)
  local faltando = {}

  if ok and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local falta = nec - disp

      if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
        table.insert(faltando, {
          nome = tostring(r.displayName or "Item"),
          falta = math.max(falta, 1),
          entregando = entr,
          status = tostring(r.status or "")
        })
      end
    end
  end

  -- Titulo da secao de materiais
  mon.setBackgroundColor(colors.black)
  mon.setTextColor(colors.cyan)
  mon.setCursorPos(2, 8)
  mon.write("MATERIAIS FALTANDO (" .. #faltando .. "):")

  local inicioY = 9
  local linhasDisponiveis = h - inicioY - 1

  if #faltando == 0 then
    preencherCaixa(1, inicioY, w, linhasDisponiveis + 1, colors.black)
    mon.setTextColor(colors.lime)
    mon.setCursorPos(2, inicioY + 1)
    mon.write("Todos os materiais ja estao com o Builder!")
  else
    local totalPaginas = math.max(1, math.ceil(#faltando / linhasDisponiveis))
    if paginaDetalhe > totalPaginas then paginaDetalhe = totalPaginas end

    local idxInicio = (paginaDetalhe - 1) * linhasDisponiveis + 1
    local y = inicioY

    for i = idxInicio, math.min(#faltando, idxInicio + linhasDisponiveis - 1) do
      local item = faltando[i]
      preencherCaixa(2, y, w - 2, 1, colors.black)

      -- Quantidade a direita
      local qtdTxt
      if item.entregando > 0 then
        qtdTxt = string.format("-%d (%d indo)", item.falta, item.entregando)
        mon.setTextColor(colors.yellow)
      else
        qtdTxt = string.format("Falta: %d", item.falta)
        mon.setTextColor(colors.red)
      end

      mon.setCursorPos(w - #qtdTxt, y)
      mon.write(qtdTxt)

      -- Nome do item a esquerda
      local maxItem = w - #qtdTxt - 4
      local nomeItem = item.nome
      if #nomeItem > maxItem then
        nomeItem = nomeItem:sub(1, maxItem - 2) .. ".."
      end
      mon.setTextColor(colors.white)
      mon.setCursorPos(2, y)
      mon.write("- " .. nomeItem)

      y = y + 1
    end

    -- Limpa linhas sobrando
    if y < h then
      preencherCaixa(1, y, w, h - y, colors.black)
    end

    -- Rodape com paginacao
    desenharFooter(string.format("Pag %d/%d", paginaDetalhe, totalPaginas))
    if totalPaginas > 1 then
      preencherCaixa(w - 11, h, 5, 1, colors.blue)
      mon.setTextColor(colors.white)
      mon.setCursorPos(w - 10, h)
      mon.write("<ANT")

      preencherCaixa(w - 5, h, 6, 1, colors.blue)
      mon.setCursorPos(w - 4, h)
      mon.write("PROX>")
    end
  end
end

-- Desenho inicial
desenharMenu(true)
local timerAtual = os.startTimer(5)

-- Loop principal
while true do
  local evento, p1, x, y = os.pullEvent()

  if evento == "timer" and p1 == timerAtual then
    if telaAtual == "MENU" then
      desenharMenu(false)
    elseif telaAtual == "LISTA" then
      desenharLista(false)
    elseif telaAtual == "DETALHE" then
      desenharDetalhe(false)
    end
    timerAtual = os.startTimer(5)

  elseif evento == "monitor_touch" then
    local mudouTela = false

    if telaAtual == "MENU" then
      if x >= btnX and x < btnX + btnLargura and y >= btnBuildY and y < btnBuildY + btnAltura then
        filtroAtual = "BUILD"
        telaAtual = "LISTA"
        mudouTela = true
      elseif x >= btnX and x < btnX + btnLargura and y >= btnUpgradeY and y < btnUpgradeY + btnAltura then
        filtroAtual = "UPGRADE"
        telaAtual = "LISTA"
        mudouTela = true
      end

    elseif telaAtual == "LISTA" then
      -- Botao VOLTAR
      if x >= w - 8 and x <= w and y >= 1 and y <= 3 then
        telaAtual = "MENU"
        mudouTela = true
      else
        -- Verifica se clicou em algum card de obra
        for _, card in ipairs(cardsClicaveis) do
          if y >= card.y1 and y <= card.y2 and x >= 2 and x <= w - 1 then
            obraSelecionada = card.obra
            paginaDetalhe = 1
            telaAtual = "DETALHE"
            mudouTela = true
            break
          end
        end
      end

    elseif telaAtual == "DETALHE" then
      -- Botao VOLTAR volta para a lista (BUILD ou UPGRADE)
      if x >= w - 8 and x <= w and y >= 1 and y <= 3 then
        telaAtual = "LISTA"
        mudouTela = true
      -- Paginacao no rodape (<ANT e PROX>)
      elseif y == h then
        if x >= w - 11 and x <= w - 7 and paginaDetalhe > 1 then
          paginaDetalhe = paginaDetalhe - 1
          mudouTela = true
        elseif x >= w - 5 and x <= w then
          paginaDetalhe = paginaDetalhe + 1
          mudouTela = true
        end
      end
    end

    if mudouTela then
      if telaAtual == "MENU" then
        desenharMenu(true)
      elseif telaAtual == "LISTA" then
        desenharLista(true)
      elseif telaAtual == "DETALHE" then
        desenharDetalhe(true)
      end
      timerAtual = os.startTimer(5)
    end
  end
end
