-- painel_colonia-v10.lua
-- Integracao Colony Integrator + ME Bridge (ATM10 / MC 1.21.1)

-- 1. Busca os perifericos
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- Lado onde o bau / postbox / stash esta encostado no ME Bridge
-- Opcoes: "up", "down", "north", "south", "east", "west"
local LADO_BAU = "up"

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

-- 3. Configuracao do Monitor 5x5
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local msgStatusAcao = nil
local corStatusAcao = colors.lime

-- Guarda as areas clicaveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local cardsClicaveis = {}
local botoesEnviarLinha = {}

-- Traducao dos estagios tecnicos do MineColonies
local function traduzirEstagio(estagio)
  if not estagio then return "EM ANDAMENTO" end
  local chave = tostring(estagio):upper()
  local mapa = {
    ["BUILD_SOLID"] = "Nivelando",
    ["SOLID"]       = "Nivelando",
    ["DECORATE"]    = "Decorando",
    ["CLEAR"]       = "Limpando terreno",
    ["STRUCTURE"]   = "Construindo",
    ["BUILD"]       = "Construindo",
    ["REMOVE"]      = "Demolindo",
    ["DESTROY"]     = "Demolindo",
    ["ENTITIES"]    = "Finalizando"
  }
  return mapa[chave] or tostring(estagio)
end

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
  if not area or not area.x1 then return false end
  return tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

-- Extrai ID tecnico e NBT do recurso retornado pelo Colony Integrator
local function extrairDadosItem(recurso)
  local itemId = nil
  local itemNbt = nil

  if type(recurso.item) == "table" then
    itemId = recurso.item.name or recurso.item.id
    itemNbt = recurso.item.nbt
  elseif type(recurso.item) == "string" then
    itemId = recurso.item
  end

  itemId = itemId or recurso.name or recurso.id
  itemNbt = itemNbt or recurso.nbt

  return itemId, itemNbt
end

-- Monta tabela de filtro para o ME Bridge (ATM10 / MC 1.21.1)
local function montarFiltroAE2(itemId, itemNbt, qtd)
  local filtro = { name = itemId }
  if itemNbt and itemNbt ~= "" then
    filtro.nbt = itemNbt
  end
  if qtd then
    filtro.count = qtd
  end
  return filtro
end

-- Consulta o ME Bridge para verificar estoque e receita
local function checarStatusAE2(itemId, itemNbt, qtdFalta)
  if not itemId then
    return "SEM_PAT", 0
  end

  local filtro = montarFiltroAE2(itemId, itemNbt)
  local okItem, noEstoque = pcall(me.getItem, filtro)
  local qtdAE = (okItem and type(noEstoque) == "table" and (noEstoque.count or noEstoque.amount)) or 0

  if qtdAE >= qtdFalta then
    return "PRONTO", qtdAE
  elseif qtdAE > 0 then
    return "PARCIAL", qtdAE
  else
    local okCraft, podeCraftar = pcall(me.isCraftable, filtro)
    if okCraft and podeCraftar then
      return "CRAFTAVEL", 0
    end
  end

  return "SEM_PAT", 0
end

-- Exporta um item para o bau encostado no ME Bridge
-- Assinatura exata do Advanced Peripherals no MC 1.21.1: me.exportItem(lado, filtro)
local function exportarItemParaBau(itemId, itemNbt, qtdParaEnviar)
  if not itemId or qtdParaEnviar <= 0 then return 0, "ID invalido" end

  local filtro = montarFiltroAE2(itemId, itemNbt, qtdParaEnviar)
  local okExp, enviados = pcall(me.exportItem, LADO_BAU, filtro)

  if okExp and type(enviados) == "number" and enviados > 0 then
    return enviados, nil
  end

  return 0, tostring(enviados or "Falha ao exportar (bau cheio ou lado errado?)")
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
  local maxTxt = w - 2
  if #texto > maxTxt then
    texto = texto:sub(1, maxTxt - 2) .. ".."
  end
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

  preencherCaixa(1, 4, w, h - 4, colors.black)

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

-- Busca a lista filtrada de itens faltantes (ignorando o que ja esta sendo entregue ou na obra)
local function obterItensFaltandoObra(obraId)
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraId)
  local faltando = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local st = tostring(r.status or ""):upper()
      local falta = nec - (disp + entr)

      -- Ignora itens que ja estao na obra (HAVE) ou em entrega pelo carteiro (DELIVERING / delivering > 0)
      local jaCoberto = (st == "HAVE") or (st == "DELIVERING") or (entr > 0) or (falta <= 0)

      if not jaCoberto then
        local itemId, itemNbt = extrairDadosItem(r)
        local statusAE, qtdAE = checarStatusAE2(itemId, itemNbt, falta)

        table.insert(faltando, {
          count = falta,
          name = tostring(r.displayName or "Item"),
          itemId = itemId,
          itemNbt = itemNbt,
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

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  areaEnviarTudo = {}
  botoesEnviarLinha = {}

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

  -- Bloco superior (linhas 4 a 6) com status a esquerda e botao ENVIAR TUDO inteiro a direita
  local txtBtnTudo = " ENVIAR TUDO "
  local btnTudoLarg = #txtBtnTudo
  local btnTudoX = w - btnTudoLarg
  local maxTextoEsquerda = btnTudoX - 3

  preencherCaixa(1, 4, btnTudoX - 1, 3, colors.black)

  if msgStatusAcao then
    local linha1 = msgStatusAcao
    local linha2 = ""
    if #linha1 > maxTextoEsquerda then
      linha2 = linha1:sub(maxTextoEsquerda + 1, maxTextoEsquerda * 2)
      linha1 = linha1:sub(1, maxTextoEsquerda)
    end
    escrever(2, 4, linha1, corStatusAcao, colors.black)
    if linha2 ~= "" then
      escrever(2, 5, linha2, corStatusAcao, colors.black)
    end
  else
    local fase = traduzirEstagio(obraSelecionada.stage)
    local txtFase = "Builder: " .. fase
    if #txtFase > maxTextoEsquerda then
      txtFase = txtFase:sub(1, maxTextoEsquerda - 2) .. ".."
    end
    escrever(2, 5, txtFase, colors.lime, colors.black)
  end

  -- Desenha o botao ENVIAR TUDO inteiro (3 linhas de altura: 4, 5 e 6)
  if #faltando > 0 then
    areaEnviarTudo = { x1 = btnTudoX, x2 = btnTudoX + btnTudoLarg - 1, y1 = 4, y2 = 6 }
    preencherCaixa(btnTudoX, 4, btnTudoLarg, 3, colors.green)
    escrever(btnTudoX, 5, txtBtnTudo, colors.white, colors.green)
  else
    preencherCaixa(btnTudoX, 4, btnTudoLarg, 3, colors.black)
  end

  -- Cabecalho da tabela (linhas 7 e 8)
  local colAE2 = w - 16
  local colAcao = w - 7

  preencherCaixa(1, 7, w, 2, colors.black)
  escrever(2, 7, "QTD", colors.yellow)
  escrever(7, 7, "ITEM SOLICITADO", colors.yellow)
  escrever(colAE2, 7, "AE2", colors.yellow)
  escrever(colAcao, 7, "ACAO", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  -- Limpa area das linhas da tabela antes de preencher
  preencherCaixa(1, 9, w, h - 9, colors.black)

  if #faltando == 0 then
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

    local qtd = tostring(req.count) .. "x"
    local item = req.name

    local maxItemLen = colAE2 - 8
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(7, linha, item, colors.white)

    -- Status no AE2
    local txtAE, corAE
    if req.statusAE == "PRONTO" then
      txtAE = "OK (" .. req.qtdAE .. ")"
      corAE = colors.lime
    elseif req.statusAE == "PARCIAL" then
      txtAE = "TEM " .. req.qtdAE
      corAE = colors.yellow
    elseif req.statusAE == "CRAFTAVEL" then
      txtAE = "CRAFT"
      corAE = colors.cyan
    else
      txtAE = "S/PAT"
      corAE = colors.red
    end
    escrever(colAE2, linha, txtAE, corAE)

    -- Botao individual ENVIAR (se houver pelo menos 1 no estoque do AE2)
    if req.qtdAE > 0 then
      local txtBtnItem = " ENVIAR "
      table.insert(botoesEnviarLinha, {
        x1 = colAcao - 1,
        x2 = colAcao + #txtBtnItem - 2,
        y1 = linha,
        y2 = linha,
        req = req
      })
      escrever(colAcao - 1, linha, txtBtnItem, colors.black, colors.lime)
    else
      escrever(colAcao, linha, "  --  ", colors.gray)
    end

    linha = linha + 1
  end

  if linha <= h - 1 then
    desenharFooter("Toque em ENVIAR ou ENVIAR TUDO")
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
          local faltando = obterItensFaltandoObra(obraSelecionada.id)
          local totalEnviados = 0
          local ultimoErro = nil

          for _, req in ipairs(faltando) do
            if req.qtdAE > 0 then
              local qtdParaEnviar = math.min(req.qtdAE, req.count)
              local env, err = exportarItemParaBau(req.itemId, req.itemNbt, qtdParaEnviar)
              if env > 0 then
                totalEnviados = totalEnviados + env
              else
                ultimoErro = err
              end
            end
          end

          if totalEnviados > 0 then
            msgStatusAcao = "Enviados " .. totalEnviados .. " itens!"
            corStatusAcao = colors.lime
          else
            msgStatusAcao = ultimoErro or "Nenhum item disponivel!"
            corStatusAcao = colors.red
          end
          renderizar(false)

        else
          for _, btn in ipairs(botoesEnviarLinha) do
            if clicouEm(tx, ty, btn) then
              local req = btn.req
              local qtdParaEnviar = math.min(req.qtdAE, req.count)
              local env, err = exportarItemParaBau(req.itemId, req.itemNbt, qtdParaEnviar)

              if env > 0 then
                msgStatusAcao = "Enviado: " .. env .. "x " .. req.name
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
    end

  elseif event == "timer" and p1 == timerId then
    renderizar(false)
    timerId = os.startTimer(5)
  end
end
