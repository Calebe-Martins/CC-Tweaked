-- ============================================================
-- Painel da Colonia - Builder v8 (otimizado + ME Bridge 0.8 + Domum)
-- ============================================================

local mon = peripheral.find("monitor")
local ci  = peripheral.find("colony_integrator")
local me  = peripheral.find("me_bridge") or peripheral.find("meBridge")

if not mon or not ci then
  print("Erro: Monitor ou Colony Integrator nao encontrado!")
  return
end

mon.setTextScale(1)
local w, h = mon.getSize()

-- Buffer: desenha numa janela oculta e mostra o quadro pronto de uma vez
local monitorFisico = mon
mon = window.create(monitorFisico, 1, 1, w, h, false)
local INTERVALO = 5
local DESTINO_EXPORT = "@top"

-- ============================================================
-- CONFIG (config.txt, formato de tabela Lua)
-- ============================================================
local ARQUIVO_CONFIG = "config.txt"

local function salvarConfig(cfg)
  local arq = fs.open(ARQUIVO_CONFIG, "w")
  arq.write("return {\n")
  arq.write("  auto = " .. tostring(cfg.auto) .. ",\n")
  arq.write("  tempoTrava = " .. tostring(cfg.tempoTrava) .. ",\n")
  arq.write("}\n")
  arq.close()
end

local function carregarConfig()
  local cfg = { auto = false, tempoTrava = 30 }
  if not fs.exists(ARQUIVO_CONFIG) then
    salvarConfig(cfg)
    return cfg
  end
  local funcao = loadfile(ARQUIVO_CONFIG)
  if funcao then
    local ok, dados = pcall(funcao)
    if ok and type(dados) == "table" then
      cfg.auto = dados.auto == true
      if type(dados.tempoTrava) == "number" and dados.tempoTrava >= 0 then
        cfg.tempoTrava = math.floor(dados.tempoTrava)
      end
      if dados.tempoTrava == nil then
        salvarConfig(cfg)
      end
    end
  end
  return cfg
end

local config = carregarConfig()

-- ============================================================
-- TEMA
-- ============================================================
local TEMA = {
  fundo     = colors.black,
  header    = colors.blue,
  headerTxt = colors.white,
  voltar    = colors.red,
  card      = colors.gray,
  cardTxt   = colors.white,
  muted     = colors.lightGray,
  build     = colors.green,
  upgrade   = colors.cyan,
  badge     = colors.lightBlue,
  ok        = colors.lime,
  espera    = colors.orange,
  falta     = colors.red,
  indo      = colors.yellow,
  secao     = colors.cyan,
  footer    = colors.gray,
  navegacao = colors.blue,
}

local CORES_NIVEL = {
  [1] = { fundo = colors.lime,      texto = colors.black },
  [2] = { fundo = colors.lightBlue, texto = colors.black },
  [3] = { fundo = colors.yellow,    texto = colors.black },
  [4] = { fundo = colors.orange,    texto = colors.black },
  [5] = { fundo = colors.magenta,   texto = colors.white },
}

local TRADUCAO = {
  [""] = "Aguardando",
  REQUEST_RESOURCES = "Aguardando recursos",
  BUILDING = "Construindo",
  DECORATION = "Decorando",
  COMPLETE = "Concluido",
}

-- ============================================================
-- DOMUM ORNAMENTUM: TABELA DE SAIDAS E MATERIAS-PRIMAS
-- ============================================================
local CORES_VIDRO = {
  "white", "orange", "magenta", "light_blue", "yellow", "lime", "pink", "gray",
  "light_gray", "cyan", "purple", "blue", "brown", "green", "red", "black"
}

local function obterFatorSaidaDomum(itemId)
  local id = tostring(itemId or ""):lower()

  -- Grupo: paperwalls (todas as variantes = 6)
  if id:find("paperwall") or id:find("paper_wall") then
    return 6
  end

  -- Grupo: timberframes / shingles / panels (todas as variantes = 4)
  if id:find("timber_frame") or id:find("timberframe") or id:find("shingle") or id:find("panel") then
    return 4
  end

  -- Grupo: lights (todas as variantes = 2)
  if id:find("light") then
    return 2
  end

  -- Grupo: doors e trapdoors (apenas fancy = 2, outras = 1)
  if id:find("door") then
    if id:find("fancy") then
      return 2
    end
    return 1
  end

  -- Grupo: vanilla blocks (apenas slab = 2, outras = 1)
  if id:find("slab") then
    return 2
  end

  -- Grupo: pillars, bricks, posts e demais variantes = 1
  return 1
end

-- Procura recursivamente pela tabela texture_data em qualquer nivel de r.item
local function buscarTextureData(tbl, profundidade)
  if type(tbl) ~= "table" or (profundidade or 0) > 5 then
    return nil
  end
  if type(tbl["domum_ornamentum:texture_data"]) == "table" then
    return tbl["domum_ornamentum:texture_data"]
  end
  if type(tbl["texture_data"]) == "table" then
    return tbl["texture_data"]
  end
  for _, v in pairs(tbl) do
    if type(v) == "table" then
      local achado = buscarTextureData(v, (profundidade or 0) + 1)
      if achado then return achado end
    end
  end
  return nil
end

-- Fallback apenas para itens do domum_ornamentum que nao possuem texture_data (ex: Glass Panel)
local function deduzirIngredienteDomumSemTextureData(itemId, qtdPorIngrediente)
  local id = tostring(itemId or ""):lower()

  if id:find("glass_panel") or id:find("glass_pane") then
    for _, cor in ipairs(CORES_VIDRO) do
      if id:find(cor) then
        return { { id = "minecraft:" .. cor .. "_stained_glass", qtdNecessaria = qtdPorIngrediente } }
      end
    end
    return { { id = "minecraft:glass", qtdNecessaria = qtdPorIngrediente } }
  end

  if id:find("paperwall") or id:find("paper_wall") then
    return {
      { id = "minecraft:paper", qtdNecessaria = qtdPorIngrediente },
      { id = "minecraft:oak_planks", qtdNecessaria = qtdPorIngrediente },
    }
  end

  return nil
end

local function extrairMateriasPrimasDomum(r, faltaReal)
  if type(r.item) ~= "table" then
    return nil
  end

  local itemId = tostring(r.item.name or "")
  local ehModDomum = itemId:lower():find("^domum_ornamentum:") ~= nil
  local texData = buscarTextureData(r.item, 0)

  if not ehModDomum and type(texData) ~= "table" then
    return nil
  end

  local fatorSaida = obterFatorSaidaDomum(itemId)
  local qtdPorIngrediente = math.ceil(faltaReal / fatorSaida)

  -- Caso 1: Tem texture_data (1 item -> manda 1x qtd; 2 itens -> manda 1x qtd de cada)
  if type(texData) == "table" then
    local mapaIngredientes = {}
    local listaIds = {}

    for _, matId in pairs(texData) do
      if type(matId) == "string" and matId ~= "" then
        if not mapaIngredientes[matId] then
          mapaIngredientes[matId] = 0
          table.insert(listaIds, matId)
        end
        mapaIngredientes[matId] = mapaIngredientes[matId] + qtdPorIngrediente
      end
    end

    if #listaIds > 0 then
      table.sort(listaIds)
      local ingredientes = {}
      for _, matId in ipairs(listaIds) do
        table.insert(ingredientes, {
          id = matId,
          qtdNecessaria = mapaIngredientes[matId],
        })
      end
      return ingredientes, fatorSaida
    end
  end

  -- Caso 2: Pertence ao mod domum_ornamentum mas veio sem texture_data (ex: Glass Panel)
  if ehModDomum then
    local deduzidos = deduzirIngredienteDomumSemTextureData(itemId, qtdPorIngrediente)
    if deduzidos then
      return deduzidos, fatorSaida
    end
  end

  return nil
end

-- ============================================================
-- ESTADO & CACHE
-- ============================================================
local tela = "MENU"          -- MENU | LISTA | DETALHE | CONFIG
local categoria = "BUILD"    -- BUILD | UPGRADE
local obraAtual = nil
local pagina = 1
local cards = {}
local areas = {}
local botoesLista = {}
local areaAnt, areaProx = nil, nil
local areaCraftTudo = nil
local areaEnviarTudo = nil

local cacheME = {
  tempo = 0,
  estoque = {},       -- [itemId] = count
  craftaveis = {},    -- [itemId] = true/false
}

local travaEnvioAuto = {} -- ["obraId:chaveItem"] = os.clock() + config.tempoTrava

local listaFaltandoAtual = {}
local avisoCraftGlobal = nil
local avisoEnviarGlobal = nil

-- ============================================================
-- HELPERS
-- ============================================================
local function preencher(x, y, larg, alt, cor)
  if larg <= 0 or alt <= 0 then return end
  mon.setBackgroundColor(cor)
  local linha = string.rep(" ", larg)
  for dy = 0, alt - 1 do
    mon.setCursorPos(x, y + dy)
    mon.write(linha)
  end
end

local function escrever(x, y, texto, corTexto, corFundo)
  mon.setBackgroundColor(corFundo or TEMA.fundo)
  mon.setTextColor(corTexto or TEMA.cardTxt)
  mon.setCursorPos(x, y)
  mon.write(texto)
end

local function cortar(texto, max)
  texto = tostring(texto)
  if max <= 0 then return "" end
  if #texto > max then
    return texto:sub(1, math.max(max - 2, 0)) .. ".."
  end
  return texto
end

local function dentro(x, y, area)
  return area ~= nil and x >= area.x1 and x <= area.x2 and y >= area.y1 and y <= area.y2
end

local function traduzir(estagio)
  if TRADUCAO[estagio] then return TRADUCAO[estagio] end
  return (tostring(estagio or ""):gsub("_", " "):lower())
end

local function obrasDa(cat)
  local lista = {}
  for _, o in ipairs(ci.getWorkOrders() or {}) do
    if tostring(o.type or ""):upper() == cat then
      table.insert(lista, o)
    end
  end
  return lista
end

local function contarPorTipo()
  local b, u = 0, 0
  for _, o in ipairs(ci.getWorkOrders() or {}) do
    local t = tostring(o.type or ""):upper()
    if t == "BUILD" then b = b + 1
    elseif t == "UPGRADE" then u = u + 1 end
  end
  return b, u
end

local function atualizarObraAtual()
  for _, o in ipairs(ci.getWorkOrders() or {}) do
    if o.id == obraAtual.id then
      obraAtual = o
      return true
    end
  end
  return false
end

local function segundosRestantesTrava(obraId, chaveItem)
  if not obraId or not chaveItem then return 0 end
  local chave = tostring(obraId) .. ":" .. tostring(chaveItem)
  local expiraEm = travaEnvioAuto[chave]
  if not expiraEm then return 0 end
  local rest = math.ceil(expiraEm - os.clock())
  if rest <= 0 then
    travaEnvioAuto[chave] = nil
    return 0
  end
  return rest
end

-- ============================================================
-- INTEGRACAO OTIMIZADA ME BRIDGE (Advanced Peripherals 0.8)
-- ============================================================
local function obterIdItem(r)
  if type(r.item) == "table" and r.item.name then
    return r.item.name
  elseif type(r.item) == "string" and r.item ~= "" then
    return r.item
  elseif r.name then
    return r.name
  end
  return nil
end

local function atualizarCacheME(forcar)
  if not me then return end
  local agora = os.clock()
  if not forcar and (agora - cacheME.tempo) < 2.5 then
    return
  end

  local novoEstoque = {}
  if me.getItems then
    local ok, itens = pcall(me.getItems)
    if ok and type(itens) == "table" then
      for _, it in ipairs(itens) do
        local nome = it.name
        if nome then
          novoEstoque[nome] = (novoEstoque[nome] or 0) + (it.count or it.amount or 0)
        end
      end
    end
  end

  local novosCraftaveis = {}
  if me.getCraftableItems then
    local ok, crafts = pcall(me.getCraftableItems)
    if ok and type(crafts) == "table" then
      for _, it in ipairs(crafts) do
        local nome = type(it) == "table" and it.name or it
        if nome then
          novosCraftaveis[nome] = true
        end
      end
    end
  end

  cacheME.estoque = novoEstoque
  cacheME.craftaveis = novosCraftaveis
  cacheME.tempo = agora
end

local function obterFaltandoDaObra(obraId)
  local ok, recursos = pcall(ci.getWorkOrderResources, obraId)
  local faltando = {}
  local temAlgoParaCraftar = false
  local temAlgoParaEnviar = false

  if ok and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local brutoFalta = (r.needs or 0) - (r.available or 0)
      local indo = r.delivering or 0

      if brutoFalta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
        local qtdFaltaBruta = math.max(brutoFalta, 1)
        local faltaReal = math.max(0, qtdFaltaBruta - indo)
        local itemId = obterIdItem(r)
        local nbtHash = (type(r.item) == "table" and r.item.nbt) or ""
        local chaveItem = tostring(itemId or r.displayName or "item") .. ":" .. tostring(nbtHash)

        -- Extrai materias-primas do Domum Ornamentum (1 item -> 1 materia-prima; 2 itens -> 2 materias-primas)
        local domumIngs, fatorDomum = extrairMateriasPrimasDomum(r, faltaReal)

        if domumIngs then
          local blocosMontaveis = math.huge
          local algumCraftavel = false
          local algumDisponivel = false

          for _, ing in ipairs(domumIngs) do
            ing.qtdME = cacheME.estoque[ing.id] or 0
            ing.craftavel = cacheME.craftaveis[ing.id] == true

            local possivelComIng = math.floor(ing.qtdME * fatorDomum)
            if possivelComIng < blocosMontaveis then
              blocosMontaveis = possivelComIng
            end

            if ing.craftavel and (ing.qtdNecessaria - ing.qtdME) > 0 then
              algumCraftavel = true
            end
            if ing.qtdME > 0 and ing.qtdNecessaria > 0 then
              algumDisponivel = true
            end
          end

          if blocosMontaveis == math.huge then blocosMontaveis = 0 end
          if algumCraftavel then temAlgoParaCraftar = true end
          if algumDisponivel and faltaReal > 0 then temAlgoParaEnviar = true end

          table.insert(faltando, {
            id = itemId,
            chaveItem = chaveItem,
            nome = tostring(r.displayName or "Item Domum"),
            falta = qtdFaltaBruta,
            faltaReal = faltaReal,
            indo = indo,
            qtdME = blocosMontaveis,
            craftavel = algumCraftavel,
            isDomum = true,
            domumIngs = domumIngs,
          })
        else
          local qtdME = (itemId and cacheME.estoque[itemId]) or 0
          local craftavel = (itemId and cacheME.craftaveis[itemId]) == true

          if craftavel and (faltaReal - qtdME) > 0 then
            temAlgoParaCraftar = true
          end
          if qtdME > 0 and faltaReal > 0 then
            temAlgoParaEnviar = true
          end

          table.insert(faltando, {
            id = itemId,
            chaveItem = chaveItem,
            nome = tostring(r.displayName or "Item"),
            falta = qtdFaltaBruta,
            faltaReal = faltaReal,
            indo = indo,
            qtdME = qtdME,
            craftavel = craftavel,
            isDomum = false,
          })
        end
      end
    end
  end

  return faltando, temAlgoParaCraftar, temAlgoParaEnviar
end

local function enviarDoME(itemId, qtd)
  if not me or not itemId or qtd <= 0 then return 0 end
  local ok, enviados = pcall(me.exportItem, DESTINO_EXPORT, { name = itemId, count = qtd })
  if ok and type(enviados) == "number" and enviados > 0 then
    cacheME.estoque[itemId] = math.max(0, (cacheME.estoque[itemId] or 0) - enviados)
    return enviados
  end
  return 0
end

local function enviarItemOuDomum(it)
  if not me or it.faltaReal <= 0 then return 0 end

  if it.isDomum and it.domumIngs then
    local totalEnviado = 0
    for _, ing in ipairs(it.domumIngs) do
      local disp = cacheME.estoque[ing.id] or 0
      if ing.qtdNecessaria > 0 and disp > 0 then
        local qtdEnviar = math.min(ing.qtdNecessaria, disp)
        local env = enviarDoME(ing.id, qtdEnviar)
        if env > 0 then
          ing.qtdME = math.max(0, (cacheME.estoque[ing.id] or 0))
          ing.qtdNecessaria = math.max(0, ing.qtdNecessaria - env)
          totalEnviado = totalEnviado + env
        end
      end
    end
    return totalEnviado
  else
    if it.id and it.qtdME > 0 then
      local qtdEnviar = math.min(it.faltaReal, it.qtdME)
      local enviados = enviarDoME(it.id, qtdEnviar)
      if enviados > 0 then
        it.qtdME = math.max(0, it.qtdME - enviados)
        it.faltaReal = math.max(0, it.faltaReal - enviados)
        return enviados
      end
    end
  end

  return 0
end

local function enviarTodosDisponiveis(lista)
  if not me then return 0 end
  local tiposEnviados = 0
  for _, it in ipairs(lista) do
    local env = enviarItemOuDomum(it)
    if env > 0 then
      tiposEnviados = tiposEnviados + 1
    end
  end
  return tiposEnviados
end

local function craftarNoME(itemId, qtd)
  if not me or not itemId or qtd <= 0 then return false end
  local ok, job = pcall(me.craftItem, { name = itemId, count = qtd })
  if ok and job then
    if type(job) == "table" and job.isCanceled then
      local okC, cancelado = pcall(job.isCanceled)
      if okC and cancelado then return false end
    end
    return true
  end
  return false
end

local function tentarCraftarUnico(itemId, qtdFalta)
  if not itemId or qtdFalta <= 0 or not cacheME.craftaveis[itemId] then
    return false
  end
  local jaCraftando = false
  if me.isItemCrafting then
    local okIng, res = pcall(me.isItemCrafting, { name = itemId })
    if okIng and res == true then jaCraftando = true end
  end
  if not jaCraftando then
    return craftarNoME(itemId, qtdFalta)
  end
  return false
end

local function craftarTodosPendentes(lista)
  if not me then return 0 end
  local pedidos = 0
  for _, it in ipairs(lista) do
    if it.isDomum and it.domumIngs then
      for _, ing in ipairs(it.domumIngs) do
        local disp = cacheME.estoque[ing.id] or 0
        local faltaIng = ing.qtdNecessaria - disp
        if tentarCraftarUnico(ing.id, faltaIng) then
          pedidos = pedidos + 1
        end
      end
    else
      local faltaNoME = it.faltaReal - it.qtdME
      if tentarCraftarUnico(it.id, faltaNoME) then
        pedidos = pedidos + 1
      end
    end
  end
  return pedidos
end

local function processarAutomatico(lista, obraId)
  if not config.auto or not me then return end
  local agora = os.clock()

  local elegiveis = {}
  for _, it in ipairs(lista) do
    if it.faltaReal > 0 then
      if segundosRestantesTrava(obraId, it.chaveItem) == 0 then
        table.insert(elegiveis, it)
      end
    end
  end

  if #elegiveis == 0 then return end

  craftarTodosPendentes(elegiveis)

  for _, it in ipairs(elegiveis) do
    local env = enviarItemOuDomum(it)
    if env > 0 and config.tempoTrava > 0 then
      local chaveTrava = tostring(obraId or "0") .. ":" .. tostring(it.chaveItem)
      travaEnvioAuto[chaveTrava] = agora + config.tempoTrava
    end
  end
end

local function processarAutoGlobal()
  if not config.auto or not me then return end
  atualizarCacheME(false)

  local ordens = ci.getWorkOrders() or {}
  for _, o in ipairs(ordens) do
    if o.isClaimed and o.id then
      local faltando = obterFaltandoDaObra(o.id)
      if #faltando > 0 then
        processarAutomatico(faltando, o.id)
      end
    end
  end
end

-- ============================================================
-- COMPONENTES
-- ============================================================
local function header(titulo, comVoltar)
  preencher(1, 1, w, 3, TEMA.header)
  local max = comVoltar and (w - 14) or (w - 4)
  escrever(3, 2, cortar(titulo, max), TEMA.headerTxt, TEMA.header)
  if comVoltar then
    preencher(w - 9, 1, 10, 3, TEMA.voltar)
    escrever(w - 7, 2, "VOLTAR", TEMA.headerTxt, TEMA.voltar)
  end
end

local function rodape(texto)
  preencher(1, h, w, 1, TEMA.footer)
  escrever(3, h, cortar(texto, w - 6), TEMA.muted, TEMA.footer)
end

local function botaoCategoria(y, titulo, qtd, cor, corTxt)
  local bw = math.min(26, w - 6)
  local bx = math.floor((w - bw) / 2) + 1
  local bh = 3
  preencher(bx, y, bw, bh, cor)

  local texto = qtd and (titulo .. " (" .. qtd .. ")") or titulo
  escrever(bx + math.floor((bw - #texto) / 2), y + 1, texto, corTxt, cor)

  return { x1 = bx, x2 = bx + bw - 1, y1 = y, y2 = y + bh - 1 }
end

-- ============================================================
-- POPUP: CONFIG
-- ============================================================
local function quebrar(texto, larg)
  local linhas, atual = {}, ""
  for palavra in texto:gmatch("%S+") do
    if atual == "" then
      atual = palavra
    elseif #atual + 1 + #palavra <= larg then
      atual = atual .. " " .. palavra
    else
      table.insert(linhas, atual)
      atual = palavra
    end
  end
  if atual ~= "" then table.insert(linhas, atual) end
  return linhas
end

local function botaoPopup(x, y, larg, texto, cor)
  preencher(x, y, larg, 3, cor)
  escrever(x + math.floor((larg - #texto) / 2), y + 1, texto, colors.white, cor)
  return { x1 = x, x2 = x + larg - 1, y1 = y, y2 = y + 2 }
end

local function desenharConfig()
  local pw = math.min(36, w - 4)
  local px = math.floor((w - pw) / 2) + 1
  local py = math.floor(h / 2) - 8
  local ph = 17

  preencher(px, py, pw, ph, TEMA.header)
  escrever(px + 2, py + 1, "CONFIGURACOES", TEMA.headerTxt, TEMA.header)

  local linhas = quebrar("Envio automatico de itens do sistema para a colonia:", pw - 4)
  for i, linha in ipairs(linhas) do
    escrever(px + 2, py + 2 + i, linha, TEMA.cardTxt, TEMA.header)
  end

  local largBtn = math.floor((pw - 6) / 2)
  local ativo = config.auto
  areas.POP_SIM = botaoPopup(px + 2, py + 5, largBtn, "SIM", ativo and TEMA.build or TEMA.card)
  areas.POP_NAO = botaoPopup(px + pw - 2 - largBtn, py + 5, largBtn, "NAO", (not ativo) and TEMA.build or TEMA.card)

  escrever(px + 2, py + 9, "Trava anti-duplicacao (seg):", TEMA.cardTxt, TEMA.header)

  local yTrava = py + 10
  preencher(px + 2, yTrava, 5, 1, TEMA.card)
  escrever(px + 3, yTrava, "-5s", colors.white, TEMA.card)
  areas.POP_TRAVA_MENOS = { x1 = px + 2, x2 = px + 6, y1 = yTrava, y2 = yTrava }

  local txtTrava = tostring(config.tempoTrava) .. "s"
  escrever(px + math.floor((pw - #txtTrava) / 2), yTrava, txtTrava, TEMA.ok, TEMA.header)

  preencher(px + pw - 7, yTrava, 5, 1, TEMA.card)
  escrever(px + pw - 6, yTrava, "+5s", colors.white, TEMA.card)
  areas.POP_TRAVA_MAIS = { x1 = px + pw - 7, x2 = px + pw - 3, y1 = yTrava, y2 = yTrava }

  areas.POP_FECHAR = botaoPopup(px + math.floor((pw - 14) / 2), py + 13, 14, "FECHAR", TEMA.voltar)
end

-- ============================================================
-- TELA: MENU
-- ============================================================
local function desenharMenu()
  preencher(1, 1, w, h, TEMA.fundo)

  local nome = "PAINEL DA COLONIA"
  if ci.getColonyName then
    local ok, n = pcall(ci.getColonyName)
    if ok and n then nome = tostring(n) end
  end
  header(nome:upper(), false)

  local sub = "SELECIONE A CATEGORIA"
  escrever(math.floor((w - #sub) / 2) + 1, 5, sub, TEMA.muted, TEMA.fundo)

  local b, u = contarPorTipo()
  local yBuild = math.floor(h * 0.3)
  areas.BUILD = botaoCategoria(yBuild, "BUILD", b, TEMA.build, colors.white)
  areas.UPGRADE = botaoCategoria(yBuild + 5, "UPGRADE", u, TEMA.upgrade, colors.black)
  areas.CONFIG = botaoCategoria(yBuild + 10, "CONFIG", nil, colors.gray, colors.white)

  local statusME = me and "ME: OK" or "ME: OFF"
  local statusModo = config.auto and (" | AUTO: ON (" .. config.tempoTrava .. "s)") or ""
  rodape("Total na fila: " .. (b + u) .. " | " .. statusME .. statusModo)
end

-- ============================================================
-- TELA: LISTA
-- ============================================================
local function desenharCard(y, o, cat)
  local nome = tostring(o.displayName or "Construcao")
  local nivelNum = tonumber(o.targetLevel or o.level)
  local nivel = tostring(nivelNum or o.targetLevel or o.level or "?")
  local corCat = (cat == "BUILD") and TEMA.build or TEMA.upgrade

  preencher(2, y, w - 2, 2, TEMA.card)
  preencher(2, y, 1, 2, corCat)

  local estiloBadge = CORES_NIVEL[nivelNum] or { fundo = TEMA.badge, texto = colors.black }
  local badge = " NV " .. nivel .. " "
  local bx = w - 1 - #badge
  escrever(bx, y, badge, estiloBadge.texto, estiloBadge.fundo)

  escrever(4, y, cortar(nome, bx - 6), TEMA.cardTxt, TEMA.card)

  if o.isClaimed then
    escrever(4, y + 1, cortar("Em obra: " .. traduzir(o.stage), w - 8), TEMA.ok, TEMA.card)
  else
    escrever(4, y + 1, "Aguardando builder", TEMA.espera, TEMA.card)
  end
end

local function desenharLista()
  preencher(1, 1, w, h, TEMA.fundo)
  header(categoria == "BUILD" and "FILA DE BUILDS" or "FILA DE UPGRADES", true)
  cards = {}

  local lista = obrasDa(categoria)
  if #lista == 0 then
    local msg = "Nenhuma obra na fila"
    escrever(math.floor((w - #msg) / 2) + 1, math.floor(h / 2), msg, TEMA.muted, TEMA.fundo)
    rodape("Voltar para escolher outra categoria")
    return
  end

  local y = 5
  local ocultas = 0
  for _, o in ipairs(lista) do
    if y + 1 >= h then
      ocultas = ocultas + 1
    else
      desenharCard(y, o, categoria)
      table.insert(cards, { x1 = 2, x2 = w - 1, y1 = y, y2 = y + 1, obra = o })
      y = y + 3
    end
  end

  if ocultas > 0 then
    rodape("Toque na obra | +" .. ocultas .. " ocultas")
  else
    rodape("Toque em uma obra para ver detalhes")
  end
end

-- ============================================================
-- TELA: DETALHE
-- ============================================================
local function desenharDetalhe()
  preencher(1, 1, w, h, TEMA.fundo)
  areaAnt, areaProx = nil, nil
  areaCraftTudo = nil
  areaEnviarTudo = nil
  botoesLista = {}

  atualizarCacheME(false)

  local nome = tostring(obraAtual.displayName or "Obra")
  local nv = tostring(obraAtual.targetLevel or "?")
  header(nome .. "  NV " .. nv, true)

  local faltando, temAlgoParaCraftar, temAlgoParaEnviar = obterFaltandoDaObra(obraAtual.id)
  listaFaltandoAtual = faltando

  if config.auto and #faltando > 0 then
    processarAutomatico(faltando, obraAtual.id)
  end

  preencher(2, 5, w - 2, 3, TEMA.card)

  if not obraAtual.isClaimed then
    escrever(4, 5, "Sem builder atribuido", TEMA.falta, TEMA.card)
  else
    escrever(4, 5, "Status: " .. traduzir(obraAtual.stage), TEMA.ok, TEMA.card)
  end

  local larguraBotoesCard = 0
  if not config.auto and me then
    local agora = os.clock()
    local xCursor = w - 1

    local txtBtnCraft = " craft "
    local corFundoCraft = temAlgoParaCraftar and colors.cyan or colors.lightGray
    local corTxtCraft = temAlgoParaCraftar and colors.white or colors.gray

    if avisoCraftGlobal and agora < avisoCraftGlobal.ate then
      txtBtnCraft = avisoCraftGlobal.texto
      corFundoCraft = avisoCraftGlobal.cor
      corTxtCraft = colors.black
    end

    local xCraft = xCursor - #txtBtnCraft
    escrever(xCraft, 6, txtBtnCraft, corTxtCraft, corFundoCraft)
    if temAlgoParaCraftar then
      areaCraftTudo = { x1 = xCraft, x2 = xCraft + #txtBtnCraft - 1, y1 = 6, y2 = 6 }
    end
    xCursor = xCraft - 1

    local txtBtnEnv = " enviar tudo "
    local corFundoEnv = temAlgoParaEnviar and colors.lime or colors.lightGray
    local corTxtEnv = temAlgoParaEnviar and colors.black or colors.gray

    if avisoEnviarGlobal and agora < avisoEnviarGlobal.ate then
      txtBtnEnv = avisoEnviarGlobal.texto
      corFundoEnv = avisoEnviarGlobal.cor
      corTxtEnv = colors.black
    end

    local xEnv = xCursor - #txtBtnEnv
    escrever(xEnv, 6, txtBtnEnv, corTxtEnv, corFundoEnv)
    if temAlgoParaEnviar then
      areaEnviarTudo = { x1 = xEnv, x2 = xEnv + #txtBtnEnv - 1, y1 = 6, y2 = 6 }
    end

    larguraBotoesCard = (w - 1) - xEnv
  end

  local espacoLinha6 = w - 6 - larguraBotoesCard
  if not obraAtual.isClaimed then
    escrever(4, 6, cortar("Va ate a cabana e clique em Build", espacoLinha6), TEMA.cardTxt, TEMA.card)
  else
    local p = obraAtual.builderHome and obraAtual.builderHome.pos
    if p then
      escrever(4, 6, cortar(string.format("Builder em %d, %d, %d", p.x, p.y, p.z), espacoLinha6), TEMA.muted, TEMA.card)
    end
  end

  local modoTxt = config.auto and " [AUTO]" or " [MANUAL]"
  escrever(4, 7, "MATERIAIS PENDENTES (" .. #faltando .. ")" .. modoTxt, TEMA.secao, TEMA.card)

  local inicio = 9
  local porPagina = math.max(h - inicio - 1, 1)
  local total = math.max(1, math.ceil(#faltando / porPagina))
  pagina = math.min(math.max(pagina, 1), total)

  if #faltando == 0 then
    escrever(4, inicio, "Todos os materiais estao com o Builder", TEMA.ok, TEMA.fundo)
  else
    local i0 = (pagina - 1) * porPagina + 1
    local i1 = math.min(i0 + porPagina - 1, #faltando)
    local y = inicio

    for i = i0, i1 do
      local it = faltando[i]
      local bg = (i % 2 == 0) and colors.lightGray or TEMA.fundo
      preencher(2, y, w - 2, 1, bg)

      local qtdExibir = (it.faltaReal > 0) and it.faltaReal or it.falta
      local qtdTexto = qtdExibir .. "x"
      local corQtd = (it.indo > 0) and TEMA.indo or TEMA.falta
      local largColunaQtd = math.max(#qtdTexto + 1, 5)
      escrever(3, y, qtdTexto, corQtd, bg)

      local xDireita = w - 1
      local segTrava = segundosRestantesTrava(obraAtual.id, it.chaveItem)

      if not config.auto and me then
        local temEstoque = false
        if it.isDomum and it.domumIngs then
          for _, ing in ipairs(it.domumIngs) do
            if (cacheME.estoque[ing.id] or 0) > 0 and ing.qtdNecessaria > 0 then
              temEstoque = true
              break
            end
          end
        else
          temEstoque = (it.qtdME > 0)
        end

        local podeEnviar = (temEstoque and it.faltaReal > 0)
        local xBtn = xDireita - 6
        local corFundoEnv = podeEnviar and colors.lime or colors.gray
        local corTxtEnv = podeEnviar and colors.black or colors.white

        escrever(xBtn, y, "enviar", corTxtEnv, corFundoEnv)

        if podeEnviar then
          table.insert(botoesLista, {
            x1 = xBtn, x2 = xBtn + 5, y1 = y, y2 = y,
            item = it,
          })
        end

        xDireita = xBtn - 2
      elseif config.auto and segTrava > 0 then
        local seloTrava = " " .. tostring(segTrava) .. "s "
        local xTrava = xDireita - #seloTrava
        escrever(xTrava, y, seloTrava, colors.black, colors.orange)
        xDireita = xTrava - 2
      end

      if me then
        local corME = TEMA.falta
        if it.qtdME >= it.faltaReal then
          corME = TEMA.ok
        elseif it.qtdME > 0 then
          corME = TEMA.indo
        end

        local qtdMETxt = tostring(it.qtdME)
        local xME = xDireita - #qtdMETxt
        escrever(xME, y, qtdMETxt, corME, bg)
        xDireita = xME - 2
      end

      local nomeExibir = it.isDomum and ("[DO] " .. it.nome) or it.nome
      local xNome = 3 + largColunaQtd
      local espacoNome = xDireita - xNome
      escrever(xNome, y, cortar(nomeExibir, espacoNome), TEMA.cardTxt, bg)

      y = y + 1
    end
  end

  preencher(1, h, w, 1, TEMA.footer)
  escrever(3, h, "Pag " .. pagina .. "/" .. total, TEMA.muted, TEMA.footer)

  if total > 1 then
    preencher(w - 15, h, 7, 1, TEMA.navegacao)
    escrever(w - 14, h, "<ANT", TEMA.headerTxt, TEMA.navegacao)
    areaAnt = { x1 = w - 15, x2 = w - 9, y1 = h, y2 = h }

    preencher(w - 7, h, 7, 1, TEMA.navegacao)
    escrever(w - 6, h, "PROX>", TEMA.headerTxt, TEMA.navegacao)
    areaProx = { x1 = w - 7, x2 = w - 1, y1 = h, y2 = h }
  end
end

-- ============================================================
-- CONTROLE
-- ============================================================
local function redesenhar()
  mon.setVisible(false)

  if tela == "DETALHE" and not atualizarObraAtual() then
    tela = "LISTA"
  end

  if tela == "MENU" then
    desenharMenu()
  elseif tela == "CONFIG" then
    desenharMenu()
    desenharConfig()
  elseif tela == "LISTA" then
    desenharLista()
  else
    desenharDetalhe()
  end

  mon.setVisible(true)
end

local function tocar(x, y)
  if tela == "MENU" then
    if dentro(x, y, areas.BUILD) then
      categoria, tela, pagina = "BUILD", "LISTA", 1
    elseif dentro(x, y, areas.UPGRADE) then
      categoria, tela, pagina = "UPGRADE", "LISTA", 1
    elseif dentro(x, y, areas.CONFIG) then
      tela = "CONFIG"
    end

  elseif tela == "LISTA" then
    if y <= 3 and x >= w - 9 then
      tela = "MENU"
    else
      for _, c in ipairs(cards) do
        if dentro(x, y, c) then
          obraAtual, pagina, tela = c.obra, 1, "DETALHE"
          atualizarCacheME(true)
          return
        end
      end
    end

  elseif tela == "CONFIG" then
    if dentro(x, y, areas.POP_SIM) then
      config.auto = true
      salvarConfig(config)
      processarAutoGlobal()
    elseif dentro(x, y, areas.POP_NAO) then
      config.auto = false
      salvarConfig(config)
    elseif dentro(x, y, areas.POP_TRAVA_MENOS) then
      config.tempoTrava = math.max(0, config.tempoTrava - 5)
      salvarConfig(config)
    elseif dentro(x, y, areas.POP_TRAVA_MAIS) then
      config.tempoTrava = math.min(300, config.tempoTrava + 5)
      salvarConfig(config)
    elseif dentro(x, y, areas.POP_FECHAR) then
      tela = "MENU"
    end

  elseif tela == "DETALHE" then
    if y <= 3 and x >= w - 9 then
      tela = "LISTA"
      return
    elseif dentro(x, y, areaAnt) then
      pagina = pagina - 1
      return
    elseif dentro(x, y, areaProx) then
      pagina = pagina + 1
      return
    elseif dentro(x, y, areaEnviarTudo) then
      local qtdEnviados = enviarTodosDisponiveis(listaFaltandoAtual)
      if qtdEnviados > 0 then
        avisoEnviarGlobal = {
          texto = " " .. qtdEnviados .. " enviado(s) ",
          cor = colors.lime,
          ate = os.clock() + 2,
        }
      end
      return
    elseif dentro(x, y, areaCraftTudo) then
      local qtdPedidos = craftarTodosPendentes(listaFaltandoAtual)
      if qtdPedidos > 0 then
        avisoCraftGlobal = {
          texto = " " .. qtdPedidos .. " pedido(s) ",
          cor = colors.lime,
          ate = os.clock() + 2,
        }
      else
        avisoCraftGlobal = {
          texto = " em andamento ",
          cor = colors.yellow,
          ate = os.clock() + 2,
        }
      end
      return
    end

    for _, btn in ipairs(botoesLista) do
      if dentro(x, y, btn) then
        enviarItemOuDomum(btn.item)
        return
      end
    end
  end
end

-- ============================================================
-- LOOP PRINCIPAL
-- ============================================================
if config.auto then
  processarAutoGlobal()
end
redesenhar()
local timer = os.startTimer(INTERVALO)

while true do
  local evento, a, x, y = os.pullEvent()

  if evento == "timer" and a == timer then
    if config.auto and tela ~= "DETALHE" then
      processarAutoGlobal()
    end
    redesenhar()
    timer = os.startTimer(INTERVALO)

  elseif evento == "monitor_touch" then
    tocar(x, y)
    redesenhar()
    timer = os.startTimer(INTERVALO)
  end
end
