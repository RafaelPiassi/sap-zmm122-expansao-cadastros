*&---------------------------------------------------------------------*
*& Report  ZMMR122
*& Expansao de Material / Cliente / Fornecedor
*& Transacao: ZMM122
*& Desenvolvedor: RPIASSI - Rafael Piassi
*&---------------------------------------------------------------------*
*& Objetivo:
*&   Expandir (estender) cadastros a novas organizacoes, copiando os
*&   dados de um registro de REFERENCIA ja existente:
*&
*&   MODO 1 - MATERIAL
*&     - Copia o material de um CENTRO DE REFERENCIA para os centros
*&       informados (ou para todos os centros das empresas informadas)
*&     - Visoes copiadas (por checkbox na tela):
*&         Basico / MRP / Contabilidade  -> MARC + MBEW
*&         Compras                       -> MARC (visao de compras)
*&         Vendas                        -> MVKE + classificacao fiscal
*&     - Gravacao por BAPI_MATERIAL_SAVEDATA
*&
*&   MODO 2 - CLIENTE
*&     - Copia os dados de EMPRESA (KNB1) de uma empresa de referencia
*&     - Copia os dados de AREA DE VENDAS (KNVV) de uma area de
*&       referencia, junto com as FUNCOES DE PARCEIRO (KNVP)
*&     - Gravacao pela API CMD_EI_API (mesma usada pela XD01/XD02)
*&
*&   MODO 3 - FORNECEDOR
*&     - Copia os dados de EMPRESA (LFB1) de uma empresa de referencia
*&     - Copia os dados de ORGANIZACAO DE COMPRAS (LFM1) de uma
*&       organizacao de referencia
*&     - Gravacao pela API VMD_EI_API (mesma usada pela XK01/XK02)
*&
*&   Toda gravacao passa por BAPI / API de cadastro - nunca por INSERT
*&   direto nas tabelas - para respeitar validacoes, numeracao interna,
*&   log de alteracoes (CDHDR/CDPOS) e determinacao de campos.
*&
*&   A tela tem o flag SIMULACAO (marcado por default): o programa faz
*&   toda a montagem e a chamada, mostra o resultado no ALV e NAO grava
*&   (ROLLBACK / test run). So desmarcando o flag e que grava.
*&
*& Tabelas SAP utilizadas:
*&   MARA / MAKT / MARC / MBEW / MVKE / MLAN - Material
*&   T001W / T001K / T001 / TVKOV / TVTA / T024E - Organizacoes
*&   KNA1 / KNB1 / KNVV / KNVP - Cliente
*&   LFA1 / LFB1 / LFM1        - Fornecedor
*&
*& Autorizacoes verificadas:
*&   M_MATE_WRK (ACTVT 01 / WERKS) - expandir material ao centro
*&   F_KNA1_BUK (ACTVT 01 / BUKRS) - cliente na empresa
*&   V_KNA1_VKO (ACTVT 01 / area)  - cliente na area de vendas
*&   F_LFA1_BUK (ACTVT 01 / BUKRS) - fornecedor na empresa
*&   M_LFM1_EKO (ACTVT 01 / EKORG) - fornecedor na org. de compras
*&
*& Observacao sobre o de-para de campos do material:
*&   As estruturas do BAPI (BAPI_MARC / BAPI_MBEW / BAPI_MVKE) usam
*&   nomes proprios, diferentes dos campos da tabela. O de-para fica
*&   concentrado na rotina F_INIT_MAPS e e aplicado dinamicamente
*&   (ASSIGN COMPONENT): campo que nao existir na release e apenas
*&   ignorado, sem dump. Para incluir um campo novo na copia basta
*&   acrescentar uma linha no de-para.
*&---------------------------------------------------------------------*
REPORT zmmr122
  NO STANDARD PAGE HEADING
  LINE-SIZE 255.

TYPE-POOLS: icon.

TABLES: mara, t001, t001w, kna1, lfa1, knvv, lfm1, mvke.

"======================================================================
" Tipos locais
"======================================================================
TYPES:
  " De-para de campos (tabela transparente -> estrutura do BAPI)
  BEGIN OF ty_map,
    de   TYPE fieldname,
    para TYPE fieldname,
  END OF ty_map,
  tt_map TYPE TABLE OF ty_map,

  " Linha do log de execucao (uma por objeto x destino)
  " status: S = gravado / E = erro / W = simulado / I = ja existia /
  "         N = chamada aceita mas nada a atualizar
  BEGIN OF ty_log,
    icone    TYPE c LENGTH 4,        "Semaforo
    tipo     TYPE c LENGTH 12,       "Material / Cliente / Fornecedor
    objeto   TYPE c LENGTH 18,       "Material / cliente / fornecedor
    descr    TYPE c LENGTH 40,       "Descricao do objeto
    dtipo    TYPE c LENGTH 18,       "Centro / Empresa / Area vendas...
    destino  TYPE c LENGTH 30,       "Chave do destino
    ddescr   TYPE c LENGTH 40,       "Descricao do destino
    visoes   TYPE c LENGTH 30,       "Visoes / dados copiados
    origem   TYPE c LENGTH 30,       "Referencia usada na copia
    status   TYPE c LENGTH 1,        "ver comentario acima
    stxt     TYPE c LENGTH 12,       "Texto do status
    mensagem TYPE c LENGTH 220,      "Mensagem do BAPI / API
  END OF ty_log,

  " Diagnostico do de-para: par que nao casa com as estruturas reais
  BEGIN OF ty_diag,
    icone    TYPE c LENGTH 4,
    tabela   TYPE c LENGTH 10,
    de       TYPE c LENGTH 20,
    para     TYPE c LENGTH 30,
    sugestao TYPE c LENGTH 40,
    situacao TYPE c LENGTH 50,
  END OF ty_diag,

  " Lista de campos de uma tabela / estrutura do dicionario
  tt_dfies TYPE TABLE OF dfies,

  " Material lido da MARA
  BEGIN OF ty_mara,
    matnr TYPE mara-matnr,
    mbrsh TYPE mara-mbrsh,
    mtart TYPE mara-mtart,
    matkl TYPE mara-matkl,
    meins TYPE mara-meins,
    lvorm TYPE mara-lvorm,
    maktx TYPE makt-maktx,
  END OF ty_mara,

  " Centro de destino (com area de avaliacao e empresa)
  BEGIN OF ty_werks,
    werks TYPE t001w-werks,
    name1 TYPE t001w-name1,
    bwkey TYPE t001w-bwkey,
    bukrs TYPE t001k-bukrs,
  END OF ty_werks,

  " Combinacao org.vendas / canal (material)
  BEGIN OF ty_vkorg,
    vkorg TYPE tvkov-vkorg,
    vtweg TYPE tvkov-vtweg,
  END OF ty_vkorg,

  " Area de vendas completa (cliente)
  BEGIN OF ty_area,
    vkorg TYPE tvta-vkorg,
    vtweg TYPE tvta-vtweg,
    spart TYPE tvta-spart,
  END OF ty_area,

  BEGIN OF ty_bukrs,
    bukrs TYPE t001-bukrs,
    butxt TYPE t001-butxt,
  END OF ty_bukrs,

  BEGIN OF ty_ekorg,
    ekorg TYPE t024e-ekorg,
    ekotx TYPE t024e-ekotx,
  END OF ty_ekorg,

  BEGIN OF ty_kna1,
    kunnr TYPE kna1-kunnr,
    name1 TYPE kna1-name1,
    ktokd TYPE kna1-ktokd,
    loevm TYPE kna1-loevm,
  END OF ty_kna1,

  " Categorias de imposto validas por pais (customizing da OVK1).
  " Tipos elementares de proposito: a tabela e lida dinamicamente e o
  " nome dela muda entre releases (ver f_le_tax_types).
  BEGIN OF ty_tskm,
    aland TYPE c LENGTH 3,   "pais de saida (= MLAN-ALAND)
    tatyp TYPE c LENGTH 4,   "categoria de imposto (MWST, ICM3, IPI3...)
  END OF ty_tskm,

  BEGIN OF ty_lfa1,
    lifnr TYPE lfa1-lifnr,
    name1 TYPE lfa1-name1,
    ktokk TYPE lfa1-ktokk,
    loevm TYPE lfa1-loevm,
  END OF ty_lfa1.

"======================================================================
" Dados globais
"======================================================================
DATA:
  gt_log   TYPE TABLE OF ty_log,
  gs_log   TYPE ty_log,
  go_alv   TYPE REF TO cl_salv_table,

  " Material
  gt_mara  TYPE TABLE OF ty_mara,
  gt_marc  TYPE TABLE OF marc,
  gt_mbew  TYPE TABLE OF mbew,
  gt_mvke  TYPE TABLE OF mvke,
  gt_mlan  TYPE TABLE OF mlan,
  gt_tskm  TYPE TABLE OF ty_tskm,   "categorias de imposto por pais

  " Cliente
  gt_kna1  TYPE TABLE OF ty_kna1,
  gt_knb1  TYPE TABLE OF knb1,
  gt_knvv  TYPE TABLE OF knvv,
  gt_knvp  TYPE TABLE OF knvp,

  " Fornecedor
  gt_lfa1  TYPE TABLE OF ty_lfa1,
  gt_lfb1  TYPE TABLE OF lfb1,
  gt_lfm1  TYPE TABLE OF lfm1,

  " Destinos
  gt_wdest TYPE TABLE OF ty_werks,
  gt_vdest TYPE TABLE OF ty_vkorg,
  gt_bdest TYPE TABLE OF ty_bukrs,
  gt_adest TYPE TABLE OF ty_area,
  gt_edest TYPE TABLE OF ty_ekorg,

  " De-para de campos
  gt_map_marc TYPE tt_map,
  gt_map_mbew TYPE tt_map,
  gt_map_mvke TYPE tt_map,
  gt_diag     TYPE TABLE OF ty_diag,   "pares sem par nas estruturas

  " Contadores
  gv_ok    TYPE i,      "expandidos de fato
  gv_erro  TYPE i,      "com erro
  gv_sim   TYPE i,      "simulados (so na simulacao)
  gv_ign   TYPE i.      "ignorados (ja existiam)

" Os titulos dos quadros (TIT_MOD, TIT_MAT, ...) sao declarados
" implicitamente pelo proprio SELECTION-SCREEN ... FRAME TITLE e
" preenchidos na INITIALIZATION - nao declarar aqui.

CONSTANTS:
  c_mat  TYPE c LENGTH 12 VALUE 'Material',
  c_cli  TYPE c LENGTH 12 VALUE 'Cliente',
  c_for  TYPE c LENGTH 12 VALUE 'Fornecedor',
  " Versao do fonte - sai no titulo do ALV para nao haver duvida sobre
  " qual versao esta ativa no sistema
  c_vers TYPE c LENGTH 4 VALUE 'v11',
  " Tentativas da chamada do BAPI descartando o campo recusado
  c_tent TYPE i VALUE 8,
  " Caracteres validos em nome de campo
  c_nome TYPE c LENGTH 37 VALUE 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'.

"======================================================================
" Classe de tratamento de eventos do ALV
"======================================================================
CLASS lcl_handler DEFINITION.
  PUBLIC SECTION.
    CLASS-METHODS on_double_click
      FOR EVENT double_click OF cl_salv_events_table
      IMPORTING row column.
ENDCLASS.

"======================================================================
" Tela de selecao
"======================================================================
SELECTION-SCREEN BEGIN OF BLOCK b_mod WITH FRAME TITLE tit_mod.
  PARAMETERS p_mat RADIOBUTTON GROUP gm DEFAULT 'X' USER-COMMAND ucmod.
  PARAMETERS p_cli RADIOBUTTON GROUP gm.
  PARAMETERS p_for RADIOBUTTON GROUP gm.
SELECTION-SCREEN END OF BLOCK b_mod.

"----------------------------------------------------------------------
" MATERIAL
"----------------------------------------------------------------------
SELECTION-SCREEN BEGIN OF BLOCK b_mat WITH FRAME TITLE tit_mat.
  SELECT-OPTIONS s_matnr FOR mara-matnr MODIF ID mat.
  SELECT-OPTIONS s_mtart FOR mara-mtart MODIF ID mat.
  SELECT-OPTIONS s_matkl FOR mara-matkl
                         DEFAULT '30004' MODIF ID mat.
  SELECTION-SCREEN SKIP 1.
  " Defaults do cenario a empresa: referencia 1000, destinos 1000..1026
  " e empresa 1000 (podem ser sobrescritos na tela). O proprio centro de
  " referencia e descartado da lista de destinos em f_le_material.
  PARAMETERS p_rwerk TYPE werks_d DEFAULT '1000' MODIF ID mat.
  SELECT-OPTIONS s_werks FOR t001w-werks
                         DEFAULT '1000' TO '1026' MODIF ID mat.
  SELECT-OPTIONS s_bukrs FOR t001-bukrs
                         DEFAULT '1000'           MODIF ID mat.
  " Valores a usar quando o valor da referencia nao existir no centro de
  " destino (em branco = o campo e descartado).
  " DTRA: deposito de producao usual da empresa, existe em todos os
  "       centros de destino em QAS e PRD.
  " 001 : unica chave de prazos cadastrada em BS03 / BS25 / 1026 - os
  "       demais centros tem a 000 da referencia e nem usam este valor.
  PARAMETERS p_lgort TYPE lgort_d    DEFAULT 'DTRA' MODIF ID mat.
  PARAMETERS p_fhori TYPE marc-fhori DEFAULT '001'  MODIF ID mat.
SELECTION-SCREEN END OF BLOCK b_mat.

SELECTION-SCREEN BEGIN OF BLOCK b_vis WITH FRAME TITLE tit_vis.
  PARAMETERS p_vbas AS CHECKBOX DEFAULT 'X' MODIF ID mat.
  PARAMETERS p_vcom AS CHECKBOX DEFAULT 'X' MODIF ID mat.
  PARAMETERS p_vven AS CHECKBOX DEFAULT 'X' MODIF ID mat.
  SELECTION-SCREEN SKIP 1.
  " Area de vendas de referencia OVBS/10 e destinos OVBS/01..99
  PARAMETERS p_rvkor TYPE vkorg DEFAULT 'OVBS' MODIF ID mat.
  PARAMETERS p_rvtwe TYPE vtweg DEFAULT '10'   MODIF ID mat.
  SELECT-OPTIONS s_vkorg FOR mvke-vkorg
                         DEFAULT 'OVBS'        MODIF ID mat.
  SELECT-OPTIONS s_vtweg FOR mvke-vtweg
                         DEFAULT '01' TO '99'  MODIF ID mat.
SELECTION-SCREEN END OF BLOCK b_vis.

"----------------------------------------------------------------------
" CLIENTE
"----------------------------------------------------------------------
SELECTION-SCREEN BEGIN OF BLOCK b_cli WITH FRAME TITLE tit_cli.
  SELECT-OPTIONS s_kunnr FOR kna1-kunnr MODIF ID cli.
  SELECTION-SCREEN SKIP 1.
  " Empresa de referencia e de destino: 1000
  PARAMETERS p_rbukc TYPE bukrs DEFAULT '1000' MODIF ID cli.
  SELECT-OPTIONS s_cbukr FOR t001-bukrs
                         DEFAULT '1000'        MODIF ID cli.
  SELECTION-SCREEN SKIP 1.
  " Area de vendas de referencia OVBS/10/20 e destinos OVBS/01..99
  " (setor de atividade de destino em branco = todos os validos da TVTA)
  PARAMETERS p_rvkoc TYPE vkorg DEFAULT 'OVBS' MODIF ID cli.
  PARAMETERS p_rvtwc TYPE vtweg DEFAULT '10'   MODIF ID cli.
  PARAMETERS p_rsprc TYPE spart DEFAULT '20'   MODIF ID cli.
  SELECT-OPTIONS s_cvkor FOR knvv-vkorg
                         DEFAULT 'OVBS'        MODIF ID cli.
  SELECT-OPTIONS s_cvtwe FOR knvv-vtweg
                         DEFAULT '01' TO '99'  MODIF ID cli.
  SELECT-OPTIONS s_cspar FOR knvv-spart MODIF ID cli.
  PARAMETERS p_cparc AS CHECKBOX DEFAULT 'X' MODIF ID cli.
SELECTION-SCREEN END OF BLOCK b_cli.

"----------------------------------------------------------------------
" FORNECEDOR
"----------------------------------------------------------------------
SELECTION-SCREEN BEGIN OF BLOCK b_for WITH FRAME TITLE tit_for.
  SELECT-OPTIONS s_lifnr FOR lfa1-lifnr MODIF ID for.
  SELECTION-SCREEN SKIP 1.
  PARAMETERS p_rbukf TYPE bukrs MODIF ID for.
  SELECT-OPTIONS s_fbukr FOR t001-bukrs MODIF ID for.
  SELECTION-SCREEN SKIP 1.
  PARAMETERS p_rekof TYPE ekorg MODIF ID for.
  SELECT-OPTIONS s_ekorg FOR lfm1-ekorg MODIF ID for.
SELECTION-SCREEN END OF BLOCK b_for.

"----------------------------------------------------------------------
" OPCOES
"----------------------------------------------------------------------
SELECTION-SCREEN BEGIN OF BLOCK b_opc WITH FRAME TITLE tit_opc.
  " Simulacao vem DESMARCADA por definicao do usuario: a execucao padrao
  " grava. Quem quiser so conferir marca o flag antes de executar.
  PARAMETERS p_teste AS CHECKBOX.
  PARAMETERS p_sobre AS CHECKBOX DEFAULT 'X'.
  PARAMETERS p_vari  TYPE disvariant-variant.
SELECTION-SCREEN END OF BLOCK b_opc.

"======================================================================
" Eventos
"======================================================================
INITIALIZATION.
  tit_mod = 'Objeto a expandir'.
  tit_mat = 'Material - selecao e destinos'.
  tit_vis = 'Material - visoes a copiar'.
  tit_cli = 'Cliente - selecao, referencia e destinos'.
  tit_for = 'Fornecedor - selecao, referencia e destinos'.
  tit_opc = 'Opcoes de execucao'.

AT SELECTION-SCREEN OUTPUT.
  PERFORM f_ajusta_tela.

AT SELECTION-SCREEN ON VALUE-REQUEST FOR p_vari.
  PERFORM f_f4_variante.

AT SELECTION-SCREEN.
  PERFORM f_valida_tela.

START-OF-SELECTION.
  PERFORM f_init_maps.

  IF p_mat = 'X'.
    PERFORM f_check_maps.
    PERFORM f_le_material.
    PERFORM f_proc_material.
  ELSEIF p_cli = 'X'.
    PERFORM f_le_cliente.
    PERFORM f_proc_cliente.
  ELSE.
    PERFORM f_le_fornecedor.
    PERFORM f_proc_fornecedor.
  ENDIF.

END-OF-SELECTION.
  PERFORM f_diag_popup.
  PERFORM f_exibe_alv.

"======================================================================
*&--------------------------------------------------------------------*
*& FORM f_ajusta_tela  - mostra/esconde os blocos conforme o modo
*&--------------------------------------------------------------------*
FORM f_ajusta_tela.

  LOOP AT SCREEN.
    CASE screen-group1.
      WHEN 'MAT'.
        IF p_mat <> 'X'.
          screen-active = 0.
        ENDIF.
      WHEN 'CLI'.
        IF p_cli <> 'X'.
          screen-active = 0.
        ENDIF.
      WHEN 'FOR'.
        IF p_for <> 'X'.
          screen-active = 0.
        ENDIF.
    ENDCASE.
    MODIFY SCREEN.
  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_valida_tela  - consistencias da tela de selecao
*&--------------------------------------------------------------------*
FORM f_valida_tela.

  DATA lv_werks TYPE t001w-werks.

  " Troca de modo (radio button) nao dispara as consistencias
  CHECK sy-ucomm <> 'UCMOD'.

  IF p_mat = 'X'.

    IF s_matnr[] IS INITIAL AND s_mtart[] IS INITIAL AND s_matkl[] IS INITIAL.
      MESSAGE 'Informe o material (ou tipo / grupo de material).' TYPE 'E'.
    ENDIF.

    IF p_rwerk IS INITIAL.
      MESSAGE 'Informe o centro de referencia da copia.' TYPE 'E'.
    ENDIF.

    SELECT SINGLE werks FROM t001w INTO lv_werks WHERE werks = p_rwerk.
    IF sy-subrc <> 0.
      MESSAGE 'Centro de referencia inexistente.' TYPE 'E'.
    ENDIF.

    IF s_werks[] IS INITIAL AND s_bukrs[] IS INITIAL.
      MESSAGE 'Informe os centros de destino ou as empresas de destino.'
        TYPE 'E'.
    ENDIF.

    IF p_vbas IS INITIAL AND p_vcom IS INITIAL AND p_vven IS INITIAL.
      MESSAGE 'Marque pelo menos uma visao a copiar.' TYPE 'E'.
    ENDIF.

    IF p_vven = 'X'.
      IF p_rvkor IS INITIAL OR p_rvtwe IS INITIAL.
        MESSAGE 'Para a visao de vendas informe a org.vendas/canal de referencia.'
          TYPE 'E'.
      ENDIF.
      IF s_vkorg[] IS INITIAL.
        MESSAGE 'Para a visao de vendas informe a org.vendas de destino.'
          TYPE 'E'.
      ENDIF.
    ENDIF.

  ELSEIF p_cli = 'X'.

    IF s_kunnr[] IS INITIAL.
      MESSAGE 'Informe o cliente a ser expandido.' TYPE 'E'.
    ENDIF.

    IF p_rbukc IS INITIAL AND p_rvkoc IS INITIAL.
      MESSAGE 'Informe a empresa e/ou a area de vendas de referencia.'
        TYPE 'E'.
    ENDIF.

    IF p_rbukc IS NOT INITIAL AND s_cbukr[] IS INITIAL.
      MESSAGE 'Informe as empresas de destino do cliente.' TYPE 'E'.
    ENDIF.

    IF p_rvkoc IS NOT INITIAL.
      IF p_rvtwc IS INITIAL OR p_rsprc IS INITIAL.
        MESSAGE 'Informe a area de vendas de referencia completa (org/canal/setor).'
          TYPE 'E'.
      ENDIF.
      IF s_cvkor[] IS INITIAL.
        MESSAGE 'Informe a org.vendas de destino do cliente.' TYPE 'E'.
      ENDIF.
    ENDIF.

  ELSE.

    IF s_lifnr[] IS INITIAL.
      MESSAGE 'Informe o fornecedor a ser expandido.' TYPE 'E'.
    ENDIF.

    IF p_rbukf IS INITIAL AND p_rekof IS INITIAL.
      MESSAGE 'Informe a empresa e/ou a organizacao de compras de referencia.'
        TYPE 'E'.
    ENDIF.

    IF p_rbukf IS NOT INITIAL AND s_fbukr[] IS INITIAL.
      MESSAGE 'Informe as empresas de destino do fornecedor.' TYPE 'E'.
    ENDIF.

    IF p_rekof IS NOT INITIAL AND s_ekorg[] IS INITIAL.
      MESSAGE 'Informe as organizacoes de compras de destino.' TYPE 'E'.
    ENDIF.

  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_init_maps  - de-para de campos tabela -> estrutura do BAPI
*&--------------------------------------------------------------------*
*& O de-para e aplicado dinamicamente: se o campo nao existir na
*& release instalada ele simplesmente nao e copiado (sem dump).
*&--------------------------------------------------------------------*
FORM f_init_maps.

  " ---- MARC -> BAPI_MARC (dados do centro: MRP / compras) ----
  PERFORM f_add_map USING 'EKGRP' 'PUR_GROUP'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'AUSME' 'ISSUE_UNIT'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'DISMM' 'MRP_TYPE'     CHANGING gt_map_marc.
  PERFORM f_add_map USING 'DISPO' 'MRP_CTRLER'   CHANGING gt_map_marc.
  " Grupo de MRP: obrigatorio na selecao de campos (BS) - sem ele o BAPI
  " devolve "MARC-DISGR/BAPI_MARC-MRP_GROUP esta definido como campo
  " obrigatorio" e a expansao do centro falha
  PERFORM f_add_map USING 'DISGR' 'MRP_GROUP'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'DISLS' 'LOTSIZEKEY'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'BESKZ' 'PROC_TYPE'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'SOBSL' 'SPPROCTYPE'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'MINBE' 'REORDER_PT'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'EISBE' 'SAFETY_STK'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'BSTMI' 'MINLOTSIZE'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'BSTMA' 'MAXLOTSIZE'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'BSTFE' 'FIXED_LOT'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'BSTRF' 'ROUND_VAL'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'MABST' 'MAX_STOCK'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'PLIFZ' 'PLND_DELRY'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'WEBAZ' 'GR_PR_TIME'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'PERKZ' 'PERIOD_IND'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'FHORI' 'SM_KEY'       CHANGING gt_map_marc.
  PERFORM f_add_map USING 'MTVFP' 'AVAILCHECK'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'XCHPF' 'BATCH_MGMT'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'LADGR' 'LOADINGGRP'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'PRCTR' 'PROFIT_CTR'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'MMSTA' 'PUR_STATUS'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'STRGR' 'PLAN_STRGP'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'VRMOD' 'CONSUMMODE'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'VINT1' 'BWD_CONS'     CHANGING gt_map_marc.
  PERFORM f_add_map USING 'VINT2' 'FWD_CONS'     CHANGING gt_map_marc.
  PERFORM f_add_map USING 'RGEKZ' 'BACKFLUSH'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'KORDB' 'SOURCELIST'   CHANGING gt_map_marc.
  " Nomes confirmados pelo diagnostico (f_check_maps) nesta release
  PERFORM f_add_map USING 'UEETO' 'OVER_TOL'     CHANGING gt_map_marc.
  PERFORM f_add_map USING 'UNETO' 'UNDER_TOL'    CHANGING gt_map_marc.
  PERFORM f_add_map USING 'DZEIT' 'INHSEPRODT'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'FEVOR' 'PRODUCTION_SCHEDULER' CHANGING gt_map_marc.
  " Deposito de producao/emissao: no BAPI o campo chama ISS_ST_LOC
  " (nao PROD_STLOC) e e obrigatorio na selecao de campos
  PERFORM f_add_map USING 'LGPRO' 'ISS_ST_LOC'   CHANGING gt_map_marc.
  PERFORM f_add_map USING 'LGFSB' 'SLOC_EXPRC'   CHANGING gt_map_marc.
  " Brasil: setor industrial p/ CFOP - tambem obrigatorio na selecao de
  " campos ("MARC-INDUS/BAPI_MARC-MAT_CFOP esta definido como campo
  " obrigatorio")
  PERFORM f_add_map USING 'INDUS' 'MAT_CFOP'     CHANGING gt_map_marc.

  " ---- MBEW -> BAPI_MBEW (contabilidade / avaliacao) ----
  PERFORM f_add_map USING 'BWTTY' 'VAL_CAT'      CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'VPRSV' 'PRICE_CTRL'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'VERPR' 'MOVING_PR'    CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'STPRS' 'STD_PRICE'    CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'PEINH' 'PRICE_UNIT'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'BKLAS' 'VAL_CLASS'    CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'EKALR' 'QTY_STRUCT'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'HRKFT' 'ORIG_GROUP'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'MLAST' 'ML_SETTLE'    CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'MLMAA' 'ML_ACTIVE'    CHANGING gt_map_mbew.
  " Campos Brasil: na MBEW sao MTUSE / MTORG / OWNPR (uso, origem e
  " producao propria) e no BAPI MAT_USAGE / MAT_ORIGIN / OWN_PRODUCED.
  " Origem e uso sao obrigatorios na selecao de campos.
  PERFORM f_add_map USING 'MTUSE' 'MATL_USAGE'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'MTORG' 'MAT_ORIGIN'   CHANGING gt_map_mbew.
  PERFORM f_add_map USING 'OWNPR' 'IN_HOUSE'     CHANGING gt_map_mbew.

  " ---- MVKE -> BAPI_MVKE (vendas) ----
  PERFORM f_add_map USING 'DWERK' 'DELYG_PLNT'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'VERSG' 'MATL_STATS'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MTPOS' 'ITEM_CAT'     CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'KTGRM' 'ACCT_ASSGT'   CHANGING gt_map_mvke.
  " Grupo de material p/ determinacao de preco: mesmo caso do DISGR -
  " obrigatorio na selecao de campos da visao de vendas
  PERFORM f_add_map USING 'KONDM' 'MAT_PR_GRP'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MVGR1' 'MATL_GRP_1'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MVGR2' 'MATL_GRP_2'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MVGR3' 'MATL_GRP_3'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MVGR4' 'MATL_GRP_4'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'MVGR5' 'MATL_GRP_5'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'PRODH' 'PROD_HIER'    CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'SKTOF' 'CASH_DISC'    CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'AUMNG' 'MIN_ORDER'    CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'LFMNG' 'MIN_DELY'     CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'SCMNG' 'DELY_UNIT'    CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'PROVG' 'COMM_GROUP'   CHANGING gt_map_mvke.
  PERFORM f_add_map USING 'VMSTA' 'SAL_STATUS'   CHANGING gt_map_mvke.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_check_maps  - valida o de-para contra as estruturas reais
*&--------------------------------------------------------------------*
*& Campo com nome errado nao gera erro na copia - ele simplesmente nao
*& e copiado, e isso so aparece quando o campo e obrigatorio (o BAPI
*& recusa) ou quando alguem confere na MM03. Esta rotina roda uma vez
*& por execucao e junta todos os pares que nao casam, para conferir a
*& lista inteira de uma vez em vez de descobrir um por rodada.
*&--------------------------------------------------------------------*
FORM f_check_maps.

  CLEAR gt_diag.

  PERFORM f_check_map USING 'MARC' 'BAPI_MARC' CHANGING gt_map_marc.
  PERFORM f_check_map USING 'MBEW' 'BAPI_MBEW' CHANGING gt_map_mbew.
  PERFORM f_check_map USING 'MVKE' 'BAPI_MVKE' CHANGING gt_map_mvke.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_check_map  - confere e corrige um de-para pelo dicionario
*&--------------------------------------------------------------------*
*& Quando o campo do BAPI nao existe com o nome informado, a rotina
*& procura na estrutura do BAPI um campo com o MESMO ELEMENTO DE DADOS
*& do campo da tabela (ex.: MARC-UEETO -> o campo do BAPI que tambem
*& usa o elemento UEETO). Achando um unico candidato o de-para e
*& corrigido na hora; achando varios, eles sao apenas listados para
*& decisao manual. Sem candidato, o par entra no popup em vermelho.
*&--------------------------------------------------------------------*
FORM f_check_map USING pv_tab  TYPE any
                       pv_bapi TYPE any
              CHANGING ct_map  TYPE tt_map.

  DATA: lt_src   TYPE tt_dfies,
        lt_dst   TYPE tt_dfies,
        ls_src   TYPE dfies,
        ls_dst   TYPE dfies,
        ls_map   TYPE ty_map,
        ls_diag  TYPE ty_diag,
        lv_srcok TYPE c LENGTH 1,
        lv_dstok TYPE c LENGTH 1,
        lv_cand  TYPE fieldname,
        lv_qtd   TYPE i,
        lv_lista TYPE c LENGTH 40.

  PERFORM f_ddic_fields USING pv_tab  CHANGING lt_src.
  PERFORM f_ddic_fields USING pv_bapi CHANGING lt_dst.

  LOOP AT ct_map INTO ls_map.

    CLEAR: lv_srcok, lv_dstok, lv_cand, lv_qtd, lv_lista, ls_src.

    READ TABLE lt_src INTO ls_src WITH KEY fieldname = ls_map-de.
    IF sy-subrc = 0.
      lv_srcok = 'X'.
    ENDIF.

    READ TABLE lt_dst TRANSPORTING NO FIELDS
      WITH KEY fieldname = ls_map-para.
    IF sy-subrc = 0.
      lv_dstok = 'X'.
    ENDIF.

    " Par completo: nada a reportar
    CHECK lv_srcok IS INITIAL OR lv_dstok IS INITIAL.

    " --- Candidatos no BAPI: mesmo elemento de dados da tabela ---
    IF lv_srcok = 'X' AND lv_dstok IS INITIAL
                      AND ls_src-rollname IS NOT INITIAL.

      LOOP AT lt_dst INTO ls_dst WHERE rollname = ls_src-rollname.
        ADD 1 TO lv_qtd.
        lv_cand = ls_dst-fieldname.
        IF lv_lista IS INITIAL.
          lv_lista = ls_dst-fieldname.
        ELSE.
          CONCATENATE lv_lista ls_dst-fieldname
                 INTO lv_lista SEPARATED BY '/'.
        ENDIF.
      ENDLOOP.

      " Sem candidato pelo elemento: o BAPI pode usar o proprio nome
      " do campo da tabela (acontece com campos Brasil)
      IF lv_qtd = 0.
        READ TABLE lt_dst TRANSPORTING NO FIELDS
          WITH KEY fieldname = ls_map-de.
        IF sy-subrc = 0.
          lv_qtd   = 1.
          lv_cand  = ls_map-de.
          lv_lista = ls_map-de.
        ENDIF.
      ENDIF.

    ENDIF.

    CLEAR ls_diag.
    ls_diag-tabela   = pv_tab.
    ls_diag-de       = ls_map-de.
    ls_diag-para     = ls_map-para.
    ls_diag-sugestao = lv_lista.

    IF lv_qtd = 1.
      " Candidato unico: corrige o de-para para esta execucao
      ls_map-para = lv_cand.
      MODIFY ct_map FROM ls_map.
      ls_diag-icone    = icon_green_light.
      ls_diag-situacao = 'Corrigido automaticamente (mesmo elemento)'.
    ELSEIF lv_qtd > 1.
      ls_diag-icone    = icon_yellow_light.
      ls_diag-situacao = 'Varios candidatos - escolher manualmente'.
    ELSEIF lv_srcok IS INITIAL AND lv_dstok IS INITIAL.
      ls_diag-icone    = icon_red_light.
      ls_diag-situacao = 'Nao existe na tabela nem no BAPI'.
    ELSEIF lv_srcok IS INITIAL.
      ls_diag-icone    = icon_red_light.
      ls_diag-situacao = 'Nao existe na tabela de origem'.
    ELSE.
      ls_diag-icone    = icon_red_light.
      ls_diag-situacao = 'Nao existe no BAPI (sem equivalente)'.
    ENDIF.

    APPEND ls_diag TO gt_diag.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_ddic_fields  - lista de campos de uma tabela / estrutura
*&--------------------------------------------------------------------*
FORM f_ddic_fields USING    pv_nome TYPE any
                   CHANGING ct_fld  TYPE tt_dfies.

  DATA lv_nome TYPE ddobjname.

  CLEAR ct_fld.
  lv_nome = pv_nome.

  CALL FUNCTION 'DDIF_FIELDINFO_GET'
    EXPORTING
      tabname        = lv_nome
    TABLES
      dfies_tab      = ct_fld
    EXCEPTIONS
      not_found      = 1
      internal_error = 2
      OTHERS         = 3.
  IF sy-subrc <> 0.
    CLEAR ct_fld.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_add_map  - inclui uma linha no de-para
*&--------------------------------------------------------------------*
FORM f_add_map USING pv_de   TYPE fieldname
                     pv_para TYPE fieldname
            CHANGING ct_map  TYPE tt_map.

  DATA ls_map TYPE ty_map.

  ls_map-de   = pv_de.
  ls_map-para = pv_para.
  APPEND ls_map TO ct_map.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_copia_map  - copia campo a campo usando o de-para
*&--------------------------------------------------------------------*
*& Campo inexistente na origem ou no destino e ignorado. Todo campo
*& preenchido marca o 'X' correspondente na estrutura de controle.
*&--------------------------------------------------------------------*
FORM f_copia_map USING is_src  TYPE any
                       it_map  TYPE tt_map
              CHANGING cs_dst  TYPE any
                       cs_dstx TYPE any.

  DATA: ls_map TYPE ty_map,
        lv_ok  TYPE c LENGTH 1.

  FIELD-SYMBOLS: <lv_src> TYPE any,
                 <lv_dst> TYPE any,
                 <lv_x>   TYPE any.

  LOOP AT it_map INTO ls_map.

    UNASSIGN: <lv_src>, <lv_dst>, <lv_x>.
    CLEAR lv_ok.

    ASSIGN COMPONENT ls_map-de OF STRUCTURE is_src TO <lv_src>.
    CHECK sy-subrc = 0.

    ASSIGN COMPONENT ls_map-para OF STRUCTURE cs_dst TO <lv_dst>.
    CHECK sy-subrc = 0.

    " Tipos incompativeis entre tabela e estrutura do BAPI apenas
    " deixam o campo de fora - nunca derrubam o programa
    TRY.
        <lv_dst> = <lv_src>.
        lv_ok = 'X'.
      CATCH cx_root.                                   "#EC NO_HANDLER
    ENDTRY.

    CHECK lv_ok = 'X'.

    IF <lv_src> IS NOT INITIAL.
      ASSIGN COMPONENT ls_map-para OF STRUCTURE cs_dstx TO <lv_x>.
      IF sy-subrc = 0.
        <lv_x> = 'X'.
      ENDIF.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_marca_x  - marca 'X' na estrutura de controle
*&--------------------------------------------------------------------*
*& Usado quando origem e destino tem os MESMOS nomes de campo
*& (APIs CMD_EI_API / VMD_EI_API, que usam os campos da tabela).
*&--------------------------------------------------------------------*
FORM f_marca_x USING is_dados TYPE any
            CHANGING cs_x     TYPE any.

  DATA: lo_str  TYPE REF TO cl_abap_structdescr,
        lt_comp TYPE abap_compdescr_tab,
        ls_comp TYPE abap_compdescr.

  FIELD-SYMBOLS: <lv_v> TYPE any,
                 <lv_x> TYPE any.

  TRY.
      lo_str ?= cl_abap_typedescr=>describe_by_data( is_dados ).
    CATCH cx_root.                                     "#EC NO_HANDLER
      RETURN.
  ENDTRY.

  lt_comp = lo_str->components.

  LOOP AT lt_comp INTO ls_comp.

    UNASSIGN: <lv_v>, <lv_x>.

    ASSIGN COMPONENT ls_comp-name OF STRUCTURE is_dados TO <lv_v>.
    CHECK sy-subrc = 0.
    CHECK <lv_v> IS NOT INITIAL.

    ASSIGN COMPONENT ls_comp-name OF STRUCTURE cs_x TO <lv_x>.
    CHECK sy-subrc = 0.

    <lv_x> = 'X'.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_copia_campo  - copia um campo (por nome) entre estruturas
*&--------------------------------------------------------------------*
*& Campo inexistente na origem ou no destino e apenas ignorado.
*&--------------------------------------------------------------------*
FORM f_copia_campo USING is_src  TYPE any
                         pv_de   TYPE fieldname
                         pv_para TYPE fieldname
                CHANGING cs_dst  TYPE any.

  FIELD-SYMBOLS: <lv_src> TYPE any,
                 <lv_dst> TYPE any.

  ASSIGN COMPONENT pv_de OF STRUCTURE is_src TO <lv_src>.
  CHECK sy-subrc = 0.

  ASSIGN COMPONENT pv_para OF STRUCTURE cs_dst TO <lv_dst>.
  CHECK sy-subrc = 0.

  TRY.
      <lv_dst> = <lv_src>.
    CATCH cx_root.                                     "#EC NO_HANDLER
  ENDTRY.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_limpa_campo  - limpa um campo se ele existir na estrutura
*&--------------------------------------------------------------------*
FORM f_limpa_campo USING pv_campo TYPE fieldname
                CHANGING cs_estr  TYPE any.

  FIELD-SYMBOLS <lv_f> TYPE any.

  ASSIGN COMPONENT pv_campo OF STRUCTURE cs_estr TO <lv_f>.
  IF sy-subrc = 0.
    CLEAR <lv_f>.
  ENDIF.

ENDFORM.

"======================================================================
" MATERIAL
"======================================================================
*&--------------------------------------------------------------------*
*& FORM f_le_material  - le materiais, referencias e destinos
*&--------------------------------------------------------------------*
FORM f_le_material.

  DATA: lt_makt  TYPE TABLE OF makt,
        ls_makt  TYPE makt,
        lt_dest  TYPE TABLE OF ty_werks,
        ls_vdest TYPE ty_vkorg.

  FIELD-SYMBOLS <ls_mara> TYPE ty_mara.

  " --- Materiais ---
  SELECT matnr mbrsh mtart matkl meins lvorm
    FROM mara
    INTO CORRESPONDING FIELDS OF TABLE gt_mara
   WHERE matnr IN s_matnr
     AND mtart IN s_mtart
     AND matkl IN s_matkl.

  IF gt_mara IS INITIAL.
    MESSAGE 'Nenhum material encontrado com a selecao informada.' TYPE 'S'
      DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  " Materiais marcados para eliminacao nao sao expandidos
  DELETE gt_mara WHERE lvorm = 'X'.
  IF gt_mara IS INITIAL.
    MESSAGE 'Todos os materiais selecionados estao marcados p/ eliminacao.'
      TYPE 'S' DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  SORT gt_mara BY matnr.

  SELECT * FROM makt
    INTO TABLE lt_makt
    FOR ALL ENTRIES IN gt_mara
   WHERE matnr = gt_mara-matnr
     AND spras = sy-langu.

  LOOP AT gt_mara ASSIGNING <ls_mara>.
    READ TABLE lt_makt INTO ls_makt WITH KEY matnr = <ls_mara>-matnr.
    IF sy-subrc = 0.
      <ls_mara>-maktx = ls_makt-maktx.
    ENDIF.
  ENDLOOP.

  " --- Dados dos centros (referencia + destinos ja existentes) ---
  SELECT * FROM marc
    INTO TABLE gt_marc
    FOR ALL ENTRIES IN gt_mara
   WHERE matnr = gt_mara-matnr.

  SELECT * FROM mbew
    INTO TABLE gt_mbew
    FOR ALL ENTRIES IN gt_mara
   WHERE matnr = gt_mara-matnr
     AND bwtar = space.

  IF p_vven = 'X'.
    SELECT * FROM mvke
      INTO TABLE gt_mvke
      FOR ALL ENTRIES IN gt_mara
     WHERE matnr = gt_mara-matnr.

    SELECT * FROM mlan
      INTO TABLE gt_mlan
      FOR ALL ENTRIES IN gt_mara
     WHERE matnr = gt_mara-matnr.

    " Categorias de imposto validas por pais (OVK1). A MLAN nem sempre
    " grava os campos TATY1..TATY9 e o BAPI recusa a classificacao
    " fiscal sem o tipo ("Pais BR nao preve tipo imposto").
    PERFORM f_le_tax_types.
  ENDIF.

  " --- Centros de destino: informados diretamente ---
  IF s_werks[] IS NOT INITIAL.
    SELECT t001w~werks t001w~name1 t001w~bwkey t001k~bukrs
      FROM t001w INNER JOIN t001k ON t001k~bwkey = t001w~bwkey
      INTO TABLE lt_dest
     WHERE t001w~werks IN s_werks.
    APPEND LINES OF lt_dest TO gt_wdest.
  ENDIF.

  " --- Centros de destino: todos os centros das empresas informadas ---
  IF s_bukrs[] IS NOT INITIAL.
    CLEAR lt_dest.
    SELECT t001w~werks t001w~name1 t001w~bwkey t001k~bukrs
      FROM t001w INNER JOIN t001k ON t001k~bwkey = t001w~bwkey
      INTO TABLE lt_dest
     WHERE t001k~bukrs IN s_bukrs.
    APPEND LINES OF lt_dest TO gt_wdest.
  ENDIF.

  SORT gt_wdest BY werks.
  DELETE ADJACENT DUPLICATES FROM gt_wdest COMPARING werks.

  " O centro de referencia nunca e destino
  DELETE gt_wdest WHERE werks = p_rwerk.

  IF gt_wdest IS INITIAL AND ( p_vbas = 'X' OR p_vcom = 'X' ).
    MESSAGE 'Nenhum centro de destino valido (verifique centros/empresas).'
      TYPE 'S' DISPLAY LIKE 'W'.
  ENDIF.

  " --- Areas de venda de destino (org.vendas x canal validos) ---
  IF p_vven = 'X'.
    SELECT vkorg vtweg FROM tvkov
      INTO TABLE gt_vdest
     WHERE vkorg IN s_vkorg
       AND vtweg IN s_vtweg.

    SORT gt_vdest BY vkorg vtweg.
    DELETE ADJACENT DUPLICATES FROM gt_vdest COMPARING vkorg vtweg.

    " A area de referencia nunca e destino
    ls_vdest-vkorg = p_rvkor.
    ls_vdest-vtweg = p_rvtwe.
    DELETE gt_vdest WHERE vkorg = ls_vdest-vkorg AND vtweg = ls_vdest-vtweg.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_le_tax_types  - categorias de imposto validas por pais
*&--------------------------------------------------------------------*
*& O de-para pais -> categoria de imposto e customizing da OVK1, mas o
*& nome da tabela muda entre releases (TSTL / TSKM / TSTL_...). A
*& leitura e dinamica de proposito: a primeira tabela que existir com
*& os campos ALAND e TATYP e usada e as outras sao ignoradas - sem
*& erro de sintaxe e sem dump se nenhuma existir.
*&--------------------------------------------------------------------*
FORM f_le_tax_types.

  DATA: lt_tab TYPE TABLE OF tabname,
        lv_tab TYPE tabname,
        lt_sel TYPE TABLE OF string,
        lv_sel TYPE string.

  CLEAR gt_tskm.

  APPEND 'TSTL' TO lt_tab.   "pais x categoria de imposto (OVK1)
  APPEND 'TSKM' TO lt_tab.   "alternativa em releases antigas

  lv_sel = 'ALAND'.
  APPEND lv_sel TO lt_sel.
  lv_sel = 'TATYP'.
  APPEND lv_sel TO lt_sel.

  LOOP AT lt_tab INTO lv_tab.

    TRY.
        SELECT (lt_sel) FROM (lv_tab)
          INTO CORRESPONDING FIELDS OF TABLE gt_tskm.
      CATCH cx_root.
        CLEAR gt_tskm.
    ENDTRY.

    IF gt_tskm IS NOT INITIAL.
      " A ordem da chave e a mesma ordem posicional das colunas
      " TAXM1..TAXM9 da MLAN
      SORT gt_tskm BY aland tatyp.
      RETURN.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_proc_material  - loop material x destino
*&--------------------------------------------------------------------*
FORM f_proc_material.

  DATA: ls_mara  TYPE ty_mara,
        ls_dest  TYPE ty_werks,
        ls_vdest TYPE ty_vkorg,
        ls_marc  TYPE marc.

  LOOP AT gt_mara INTO ls_mara.

    " Material precisa existir no centro de referencia
    READ TABLE gt_marc INTO ls_marc
      WITH KEY matnr = ls_mara-matnr
               werks = p_rwerk.
    IF sy-subrc <> 0 AND ( p_vbas = 'X' OR p_vcom = 'X' ).
      PERFORM f_log USING c_mat ls_mara-matnr ls_mara-maktx
                          'Centro' p_rwerk space
                          space p_rwerk
                          'E'
                          'Material nao existe no centro de referencia.'.
      CONTINUE.
    ENDIF.

    " --- Visoes de centro (basico / MRP / contabilidade / compras) ---
    IF p_vbas = 'X' OR p_vcom = 'X'.
      LOOP AT gt_wdest INTO ls_dest.
        PERFORM f_mat_centro USING ls_mara ls_dest.
      ENDLOOP.
    ENDIF.

    " --- Visao de vendas ---
    IF p_vven = 'X'.
      LOOP AT gt_vdest INTO ls_vdest.
        PERFORM f_mat_vendas USING ls_mara ls_vdest.
      ENDLOOP.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_mat_centro  - expande o material a um centro (BAPI)
*&--------------------------------------------------------------------*
FORM f_mat_centro USING ps_mara TYPE ty_mara
                        ps_dest TYPE ty_werks.

  DATA: ls_head   TYPE bapimathead,
        ls_marc   TYPE bapi_marc,
        ls_marcx  TYPE bapi_marcx,
        ls_mbew   TYPE bapi_mbew,
        ls_mbewx  TYPE bapi_mbewx,
        ls_return TYPE bapiret2,
        lt_msg    TYPE TABLE OF bapi_matreturn2,
        ls_ref    TYPE marc,
        ls_exi    TYPE marc,
        ls_rbew   TYPE mbew,
        ls_ebew   TYPE mbew,
        lv_visoes TYPE c LENGTH 30,
        lv_msg    TYPE c LENGTH 220,
        lv_campo  TYPE fieldname,
        lv_ignora TYPE c LENGTH 120,
        lv_tent   TYPE c LENGTH 120,
        lv_alt    TYPE c LENGTH 30,
        lv_nada   TYPE c LENGTH 1,
        lv_stat   TYPE c LENGTH 1,
        lv_existe TYPE c LENGTH 1.

  " --- Ja existe? ---
  READ TABLE gt_marc INTO ls_exi
    WITH KEY matnr = ps_mara-matnr
             werks = ps_dest-werks.
  IF sy-subrc = 0.
    lv_existe = 'X'.
    IF p_sobre IS INITIAL.
      PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                          'Centro' ps_dest-werks ps_dest-name1
                          space p_rwerk
                          'I'
                          'Material ja existe no centro - nada foi feito.'.
      RETURN.
    ENDIF.
  ENDIF.

  " --- Autorizacao no centro de destino ---
  AUTHORITY-CHECK OBJECT 'M_MATE_WRK'
           ID 'ACTVT' FIELD '01'
           ID 'WERKS' FIELD ps_dest-werks.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                        'Centro' ps_dest-werks ps_dest-name1
                        space p_rwerk
                        'E'
                        'Sem autorizacao (M_MATE_WRK) para o centro de destino.'.
    RETURN.
  ENDIF.

  READ TABLE gt_marc INTO ls_ref
    WITH KEY matnr = ps_mara-matnr
             werks = p_rwerk.

  " --- Cabecalho / visoes ---
  ls_head-material   = ps_mara-matnr.
  ls_head-ind_sector = ps_mara-mbrsh.
  ls_head-matl_type  = ps_mara-mtart.

  " O BAPI exige BASIC_VIEW = 'X' em qualquer chamada - sem isso ele
  " devolve "Operacao impossivel (p.ex. tipo material errado, centro...)".
  " Como CLIENTDATA nao e enviado, nada do nivel cliente e alterado.
  ls_head-basic_view = 'X'.

  IF p_vbas = 'X'.
    ls_head-mrp_view     = 'X'.
    ls_head-account_view = 'X'.
    lv_visoes = 'Basico/MRP/Contab.'.
  ENDIF.

  IF p_vcom = 'X'.
    ls_head-purchase_view = 'X'.
    IF lv_visoes IS INITIAL.
      lv_visoes = 'Compras'.
    ELSE.
      CONCATENATE lv_visoes '+Compras' INTO lv_visoes.
    ENDIF.
  ENDIF.

  " --- Dados do centro (MARC) ---
  ls_marc-plant  = ps_dest-werks.
  ls_marcx-plant = ps_dest-werks.
  PERFORM f_copia_map USING ls_ref gt_map_marc
                   CHANGING ls_marc ls_marcx.

  " Deposito da referencia pode nao existir no centro de destino
  PERFORM f_ajusta_lgort USING ps_dest-werks 'ISS_ST_LOC'
                      CHANGING ls_marc ls_marcx.
  PERFORM f_ajusta_lgort USING ps_dest-werks 'SLOC_EXPRC'
                      CHANGING ls_marc ls_marcx.

  " --- Avaliacao / contabilidade (MBEW) ---
  IF p_vbas = 'X'.
    READ TABLE gt_mbew INTO ls_rbew
      WITH KEY matnr = ps_mara-matnr
               bwkey = p_rwerk
               bwtar = space.
    IF sy-subrc = 0.
      ls_mbew-val_area  = ps_dest-bwkey.
      ls_mbewx-val_area = ps_dest-bwkey.
      PERFORM f_copia_map USING ls_rbew gt_map_mbew
                       CHANGING ls_mbew ls_mbewx.

      " Se ja existe avaliacao no destino nao mexe no preco
      READ TABLE gt_mbew INTO ls_ebew
        WITH KEY matnr = ps_mara-matnr
                 bwkey = ps_dest-bwkey
                 bwtar = space.
      IF sy-subrc = 0.
        CLEAR: ls_mbew-moving_pr, ls_mbewx-moving_pr,
               ls_mbew-std_price, ls_mbewx-std_price.
      ENDIF.
    ELSE.
      " Sem MBEW de referencia a visao contabil nao pode ser criada
      ls_head-account_view = space.
    ENDIF.
  ENDIF.

  " --- Chamada do BAPI ---
  " Valor de customizing do centro de referencia pode nao existir no
  " centro de destino (chave de prazos, planejador, deposito, centro de
  " lucro...). Nesse caso o BAPI recusa citando o campo: o programa
  " limpa esse campo e repete a chamada, ate C_TENT tentativas. Os
  " campos descartados saem na mensagem do log.
  CLEAR: lv_ignora, lv_tent.

  DO c_tent TIMES.

    " O BAPI nao limpa a tabela de mensagens entre chamadas: sem o
    " REFRESH as mensagens da tentativa anterior ficariam misturadas
    CLEAR ls_return.
    REFRESH lt_msg.

    CALL FUNCTION 'BAPI_MATERIAL_SAVEDATA'
      EXPORTING
        headdata       = ls_head
        plantdata      = ls_marc
        plantdatax     = ls_marcx
        valuationdata  = ls_mbew
        valuationdatax = ls_mbewx
      IMPORTING
        return         = ls_return
      TABLES
        returnmessages = lt_msg.

    PERFORM f_msg_material USING ls_return lt_msg CHANGING lv_msg.

    " Sem erro: segue para o commit / rollback da simulacao
    IF NOT ls_return-type CA 'EA'.
      EXIT.
    ENDIF.

    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

    " Erro: da para repetir sem o campo recusado?
    CLEAR lv_campo.
    PERFORM f_campo_erro USING ls_return lt_msg lv_ignora ls_marc ls_mbew
                      CHANGING lv_campo.

    IF lv_campo IS INITIAL.
      " Recusa que nao cita campo: tenta os suspeitos conhecidos
      PERFORM f_campo_extra USING lt_msg lv_ignora CHANGING lv_campo.
    ENDIF.

    IF lv_campo IS INITIAL.
      " Nenhum campo mais para descartar: erro definitivo
      PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.
      PERFORM f_marca_msg USING 'alt' lv_tent   CHANGING lv_msg.
      PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                          'Centro' ps_dest-werks ps_dest-name1
                          lv_visoes p_rwerk
                          'E' lv_msg.
      RETURN.
    ENDIF.

    " --- Campo tem valor alternativo na tela? tenta ele antes de
    "     simplesmente descartar (chave de prazos, deposito...) ---
    CLEAR lv_alt.
    PERFORM f_valor_alt USING lv_campo lv_tent CHANGING lv_alt.

    IF lv_alt IS NOT INITIAL.

      PERFORM f_seta_campo USING lv_campo lv_alt
                        CHANGING ls_marc ls_marcx.

      IF lv_tent IS INITIAL.
        lv_tent = lv_campo.
      ELSE.
        CONCATENATE lv_tent lv_campo INTO lv_tent SEPARATED BY ','.
      ENDIF.

      CONTINUE.
    ENDIF.

    " --- Sem alternativa: descarta o campo ---
    PERFORM f_limpa_campo USING lv_campo CHANGING ls_marc.
    PERFORM f_limpa_campo USING lv_campo CHANGING ls_marcx.
    PERFORM f_limpa_campo USING lv_campo CHANGING ls_mbew.
    PERFORM f_limpa_campo USING lv_campo CHANGING ls_mbewx.

    IF lv_ignora IS INITIAL.
      lv_ignora = lv_campo.
    ELSE.
      CONCATENATE lv_ignora lv_campo INTO lv_ignora SEPARATED BY ','.
    ENDIF.

  ENDDO.

  " Ainda com erro depois de todas as tentativas
  IF ls_return-type CA 'EA'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.
    PERFORM f_marca_msg USING 'alt' lv_tent   CHANGING lv_msg.
    PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                        'Centro' ps_dest-werks ps_dest-name1
                        lv_visoes p_rwerk
                        'E' lv_msg.
    RETURN.
  ENDIF.

  " Campos descartados / substituidos entram na mensagem
  PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.
  PERFORM f_marca_msg USING 'alt' lv_tent   CHANGING lv_msg.

  " O BAPI aceitou a chamada, mas pode nao ter havido nada a atualizar
  CLEAR lv_nada.
  PERFORM f_nada_atualizar USING lt_msg CHANGING lv_nada.

  IF p_teste = 'X'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    IF lv_msg IS INITIAL.
      lv_msg = 'Simulacao OK - nada gravado.'.
    ENDIF.
    lv_stat = 'W'.
  ELSE.
    CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
      EXPORTING
        wait = 'X'.
    IF lv_msg IS INITIAL.
      IF lv_existe = 'X'.
        lv_msg = 'Dados do centro atualizados.'.
      ELSE.
        lv_msg = 'Material expandido ao centro.'.
      ENDIF.
    ENDIF.
    lv_stat = 'S'.
  ENDIF.

  " Nada a atualizar tem status proprio (azul), para nao contar como
  " expansao nem como simulacao que passaria
  IF lv_nada = 'X'.
    lv_stat = 'N'.
  ENDIF.

  PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                      'Centro' ps_dest-werks ps_dest-name1
                      lv_visoes p_rwerk
                      lv_stat lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_mat_vendas  - expande a visao de vendas (MVKE) do material
*&--------------------------------------------------------------------*
FORM f_mat_vendas USING ps_mara  TYPE ty_mara
                        ps_vdest TYPE ty_vkorg.

  DATA: ls_head   TYPE bapimathead,
        ls_mvke   TYPE bapi_mvke,
        ls_mvkex  TYPE bapi_mvkex,
        ls_return TYPE bapiret2,
        lt_msg    TYPE TABLE OF bapi_matreturn2,
        lt_tax    TYPE TABLE OF bapi_mlan,
        ls_tax    TYPE bapi_mlan,
        ls_ref    TYPE mvke,
        ls_exi    TYPE mvke,
        ls_mlan   TYPE mlan,
        lt_taty   TYPE TABLE OF ty_tskm,
        ls_tskm   TYPE ty_tskm,
        ls_taty   TYPE ty_tskm,
        lv_taty   TYPE c LENGTH 4,
        lv_idx    TYPE i,
        lv_n      TYPE c LENGTH 1,
        lv_cmlan  TYPE fieldname,
        lv_cbapi  TYPE fieldname,
        lv_werks  TYPE t001w-werks,
        lv_aux    TYPE t001w-werks,
        lv_dest   TYPE c LENGTH 30,
        lv_msg    TYPE c LENGTH 220,
        lv_campo  TYPE fieldname,
        lv_ignora TYPE c LENGTH 120,
        lv_nada   TYPE c LENGTH 1,
        lv_stat   TYPE c LENGTH 1,
        lv_orig   TYPE c LENGTH 30.

  FIELD-SYMBOLS: <lv_dwerk> TYPE any,
                 <lv_val>   TYPE any.

  CONCATENATE ps_vdest-vkorg '/' ps_vdest-vtweg INTO lv_dest.
  CONCATENATE p_rvkor '/' p_rvtwe INTO lv_orig.

  " --- Referencia ---
  READ TABLE gt_mvke INTO ls_ref
    WITH KEY matnr = ps_mara-matnr
             vkorg = p_rvkor
             vtweg = p_rvtwe.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                        'Area de vendas' lv_dest space
                        'Vendas' lv_orig
                        'E'
                        'Material nao existe na area de vendas de referencia.'.
    RETURN.
  ENDIF.

  " --- Ja existe? ---
  READ TABLE gt_mvke INTO ls_exi
    WITH KEY matnr = ps_mara-matnr
             vkorg = ps_vdest-vkorg
             vtweg = ps_vdest-vtweg.
  IF sy-subrc = 0 AND p_sobre IS INITIAL.
    PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                        'Area de vendas' lv_dest space
                        'Vendas' lv_orig
                        'I'
                        'Visao de vendas ja existe - nada foi feito.'.
    RETURN.
  ENDIF.

  ls_head-material   = ps_mara-matnr.
  ls_head-ind_sector = ps_mara-mbrsh.
  ls_head-matl_type  = ps_mara-mtart.
  " BASIC_VIEW obrigatorio em toda chamada do BAPI (ver f_mat_centro)
  ls_head-basic_view = 'X'.
  ls_head-sales_view = 'X'.

  ls_mvke-sales_org   = ps_vdest-vkorg.
  ls_mvke-distr_chan  = ps_vdest-vtweg.
  ls_mvkex-sales_org  = ps_vdest-vkorg.
  ls_mvkex-distr_chan = ps_vdest-vtweg.

  PERFORM f_copia_map USING ls_ref gt_map_mvke
                   CHANGING ls_mvke ls_mvkex.

  " Centro fornecedor copiado da referencia: so mantem se o centro
  " realmente existir (senao o BAPI acusa erro de determinacao).
  ASSIGN COMPONENT 'DELYG_PLNT' OF STRUCTURE ls_mvke TO <lv_dwerk>.
  IF sy-subrc = 0 AND <lv_dwerk> IS NOT INITIAL.
    lv_werks = <lv_dwerk>.
    SELECT SINGLE werks FROM t001w INTO lv_aux
     WHERE werks = lv_werks.
    IF sy-subrc <> 0.
      CLEAR <lv_dwerk>.
      ASSIGN COMPONENT 'DELYG_PLNT' OF STRUCTURE ls_mvkex TO <lv_dwerk>.
      IF sy-subrc = 0.
        CLEAR <lv_dwerk>.
      ENDIF.
    ENDIF.
  ENDIF.

  " --- Classificacao fiscal (MLAN) - obrigatoria para criar vendas ---
  " A MLAN guarda ate 9 categorias por pais (TATY1/TAXM1 ... TATY9/TAXM9)
  " e o BAPI espera TAX_TYPE_n / TAXCLASS_n. A copia e feita por
  " ASSIGN COMPONENT: categoria que nao existir e simplesmente pulada.
  LOOP AT gt_mlan INTO ls_mlan WHERE matnr = ps_mara-matnr.

    " Categorias validas do pais (OVK1) - usadas quando a MLAN
    " nao tem (ou nao preenche) os campos TATY1..TATY9. Sem o tipo o
    " BAPI recusa com "Pais BR nao preve tipo imposto".
    CLEAR lt_taty.
    LOOP AT gt_tskm INTO ls_tskm WHERE aland = ls_mlan-aland.
      APPEND ls_tskm TO lt_taty.
    ENDLOOP.

    CLEAR ls_tax.
    PERFORM f_copia_campo USING ls_mlan 'ALAND' 'DEPCOUNTRY'
                       CHANGING ls_tax.

    DO 9 TIMES.

      lv_idx = sy-index.
      lv_n   = sy-index.

      " --- Tipo de imposto: o da MLAN, senao o n-esimo do customizing --
      CLEAR lv_taty.
      CONCATENATE 'TATY' lv_n INTO lv_cmlan.
      ASSIGN COMPONENT lv_cmlan OF STRUCTURE ls_mlan TO <lv_val>.
      IF sy-subrc = 0.
        lv_taty = <lv_val>.
      ENDIF.

      IF lv_taty IS INITIAL.
        READ TABLE lt_taty INTO ls_taty INDEX lv_idx.
        IF sy-subrc = 0.
          lv_taty = ls_taty-tatyp.
        ENDIF.
      ENDIF.

      " Sem tipo valido a posicao nao e enviada (nem a classificacao)
      CHECK lv_taty IS NOT INITIAL.

      CONCATENATE 'TAX_TYPE_' lv_n INTO lv_cbapi.
      ASSIGN COMPONENT lv_cbapi OF STRUCTURE ls_tax TO <lv_val>.
      IF sy-subrc = 0.
        <lv_val> = lv_taty.
      ENDIF.

      CONCATENATE 'TAXM' lv_n INTO lv_cmlan.
      CONCATENATE 'TAXCLASS_' lv_n INTO lv_cbapi.
      PERFORM f_copia_campo USING ls_mlan lv_cmlan lv_cbapi
                         CHANGING ls_tax.

    ENDDO.

    APPEND ls_tax TO lt_tax.

  ENDLOOP.

  " Mesma logica do centro: valor que a area de vendas de destino nao
  " aceita e descartado e a chamada e repetida (ver f_mat_centro).
  CLEAR lv_ignora.

  DO c_tent TIMES.

    " Ver f_mat_centro: a tabela de mensagens nao e limpa pelo BAPI
    CLEAR ls_return.
    REFRESH lt_msg.

    CALL FUNCTION 'BAPI_MATERIAL_SAVEDATA'
      EXPORTING
        headdata           = ls_head
        salesdata          = ls_mvke
        salesdatax         = ls_mvkex
      IMPORTING
        return             = ls_return
      TABLES
        taxclassifications = lt_tax
        returnmessages     = lt_msg.

    PERFORM f_msg_material USING ls_return lt_msg CHANGING lv_msg.

    IF NOT ls_return-type CA 'EA'.
      EXIT.
    ENDIF.

    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

    CLEAR lv_campo.
    PERFORM f_campo_erro USING ls_return lt_msg lv_ignora ls_mvke ls_mvke
                      CHANGING lv_campo.

    IF lv_campo IS INITIAL.
      PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.
      PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                          'Area de vendas' lv_dest space
                          'Vendas' lv_orig
                          'E' lv_msg.
      RETURN.
    ENDIF.

    PERFORM f_limpa_campo USING lv_campo CHANGING ls_mvke.
    PERFORM f_limpa_campo USING lv_campo CHANGING ls_mvkex.

    IF lv_ignora IS INITIAL.
      lv_ignora = lv_campo.
    ELSE.
      CONCATENATE lv_ignora lv_campo INTO lv_ignora SEPARATED BY ','.
    ENDIF.

  ENDDO.

  IF ls_return-type CA 'EA'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.
    PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                        'Area de vendas' lv_dest space
                        'Vendas' lv_orig
                        'E' lv_msg.
    RETURN.
  ENDIF.

  PERFORM f_marca_msg USING 'sem' lv_ignora CHANGING lv_msg.

  " Ver f_mat_centro: chamada aceita mas sem nada para atualizar
  CLEAR lv_nada.
  PERFORM f_nada_atualizar USING lt_msg CHANGING lv_nada.

  IF p_teste = 'X'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    IF lv_msg IS INITIAL.
      lv_msg = 'Simulacao OK - nada gravado.'.
    ENDIF.
    lv_stat = 'W'.
  ELSE.
    CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
      EXPORTING
        wait = 'X'.
    IF lv_msg IS INITIAL.
      lv_msg = 'Visao de vendas criada/atualizada.'.
    ENDIF.
    lv_stat = 'S'.
  ENDIF.

  IF lv_nada = 'X'.
    lv_stat = 'N'.
  ENDIF.

  PERFORM f_log USING c_mat ps_mara-matnr ps_mara-maktx
                      'Area de vendas' lv_dest space
                      'Vendas' lv_orig
                      lv_stat lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_nada_atualizar  - o BAPI aceitou mas nao mudou nada
*&--------------------------------------------------------------------*
*& Reconhece a mensagem "Mat.nao pode ser atualizado porque nenh.dados
*& atualizaveis foram informados": a chamada nao da erro, mas nada e
*& gravado (acontece quando o objeto ja existe no destino e a copia da
*& referencia nao traz nenhum valor novo). A linha vai para o log com
*& status proprio, para nao ser contada como expansao.
*&
*& A mensagem vem no idioma do usuario, por isso a deteccao usa dois
*& pedacos do texto (PT e EN) em vez do texto todo. Se algum dia o
*& codigo da mensagem for conhecido, comparar por ele e mais estavel.
*&--------------------------------------------------------------------*
FORM f_nada_atualizar USING    pt_msg  TYPE STANDARD TABLE
                      CHANGING pv_nada TYPE any.

  DATA: ls_msg TYPE bapi_matreturn2,
        lv_txt TYPE c LENGTH 220.

  CLEAR pv_nada.

  LOOP AT pt_msg INTO ls_msg.

    CHECK ls_msg-message IS NOT INITIAL.

    lv_txt = ls_msg-message.
    TRANSLATE lv_txt TO UPPER CASE.

    " PT: "...porque nenh.dados atualizaveis foram informados"
    IF lv_txt CS 'NENH' AND lv_txt CS 'ATUALIZ'.
      pv_nada = 'X'.
      RETURN.
    ENDIF.

    " EN: "...no updatable data was provided"
    IF lv_txt CS 'UPDAT' AND lv_txt CS ' NO '.
      pv_nada = 'X'.
      RETURN.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_msg_material  - concatena as mensagens do BAPI do material
*&--------------------------------------------------------------------*
FORM f_msg_material USING ps_return TYPE bapiret2
                          pt_msg    TYPE STANDARD TABLE
                 CHANGING pv_msg    TYPE any.

  DATA: ls_msg TYPE bapi_matreturn2,
        lv_txt TYPE c LENGTH 220.

  CLEAR pv_msg.

  LOOP AT pt_msg INTO ls_msg.
    CHECK ls_msg-message IS NOT INITIAL.
    IF lv_txt IS INITIAL.
      lv_txt = ls_msg-message.
    ELSE.
      CONCATENATE lv_txt ' | ' ls_msg-message INTO lv_txt.
    ENDIF.
  ENDLOOP.

  IF lv_txt IS INITIAL.
    lv_txt = ps_return-message.
  ENDIF.

  pv_msg = lv_txt.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_campo_erro  - qual campo do BAPI causou o erro
*&--------------------------------------------------------------------*
*& Devolve o campo da estrutura do BAPI citado na mensagem de erro,
*& para a chamada ser repetida sem ele. O nome vem do proprio BAPI
*& (campo FIELD da mensagem) ou, na falta dele, do texto - as mensagens
*& do material citam o campo no formato TABELA-CAMPO/BAPI_XXXX-CAMPO.
*& Campo ja descartado antes (PV_IGNORA) e campo-chave nao entram, para
*& nao repetir sem fim nem quebrar a identificacao do registro.
*&--------------------------------------------------------------------*
FORM f_campo_erro USING ps_return TYPE bapiret2
                        pt_msg    TYPE STANDARD TABLE
                        pv_ignora TYPE any
                        is_est1   TYPE any
                        is_est2   TYPE any
               CHANGING pv_campo  TYPE any.

  DATA: ls_msg  TYPE bapi_matreturn2,
        lt_cand TYPE TABLE OF fieldname,
        lv_cand TYPE fieldname,
        lv_tfld TYPE fieldname,
        lv_txt  TYPE c LENGTH 220,
        lv_aux  TYPE c LENGTH 220,
        lv_off  TYPE i.

  FIELD-SYMBOLS: <lv_fld> TYPE any,
                 <lv_any> TYPE any.

  CLEAR pv_campo.

  LOOP AT pt_msg INTO ls_msg.

    CHECK ls_msg-type CA 'EA'.

    CLEAR: lt_cand, lv_tfld.

    " 1) Nome do campo do BAPI no proprio texto (".../BAPI_XXXX-CAMPO").
    "    E a fonte mais confiavel: vem o nome do BAPI, nao o da tabela.
    lv_txt = ls_msg-message.
    TRANSLATE lv_txt TO UPPER CASE.
    FIND 'BAPI_' IN lv_txt MATCH OFFSET lv_off.
    IF sy-subrc = 0.
      lv_aux = lv_txt+lv_off.
      FIND '-' IN lv_aux MATCH OFFSET lv_off.
      IF sy-subrc = 0.
        lv_off = lv_off + 1.
        lv_txt = lv_aux+lv_off.
        PERFORM f_corta_nome CHANGING lv_txt.
        lv_cand = lv_txt.
        APPEND lv_cand TO lt_cand.
      ENDIF.
    ENDIF.

    " 2) Campo informado pelo BAPI. O componente FIELD nao existe na
    "    estrutura da mensagem em toda release (acesso dinamico) e,
    "    quando existe, costuma vir o campo da TABELA ("MARC-FHORI").
    UNASSIGN <lv_fld>.
    ASSIGN COMPONENT 'FIELD' OF STRUCTURE ls_msg TO <lv_fld>.

    IF <lv_fld> IS ASSIGNED AND <lv_fld> IS NOT INITIAL.
      lv_aux = <lv_fld>.
      TRANSLATE lv_aux TO UPPER CASE.
      FIND '-' IN lv_aux MATCH OFFSET lv_off.
      IF sy-subrc = 0.
        lv_off = lv_off + 1.
        lv_txt = lv_aux+lv_off.
      ELSE.
        lv_txt = lv_aux.
      ENDIF.
      PERFORM f_corta_nome CHANGING lv_txt.
      lv_tfld = lv_txt.
      APPEND lv_tfld TO lt_cand.
    ENDIF.

    " 3) Campo da tabela -> campo do BAPI pelo proprio de-para
    IF lv_tfld IS NOT INITIAL.
      CLEAR lv_cand.
      PERFORM f_map_para USING lv_tfld CHANGING lv_cand.
      IF lv_cand IS NOT INITIAL.
        APPEND lv_cand TO lt_cand.
      ENDIF.
    ENDIF.

    " --- Usa o primeiro candidato que exista mesmo na estrutura ---
    LOOP AT lt_cand INTO lv_cand.

      CHECK lv_cand IS NOT INITIAL.

      " Campo-chave nao pode ser descartado
      IF lv_cand = 'MATERIAL' OR lv_cand = 'PLANT'
         OR lv_cand = 'VAL_AREA' OR lv_cand = 'VAL_TYPE'
         OR lv_cand = 'SALES_ORG' OR lv_cand = 'DISTR_CHAN'.
        CONTINUE.
      ENDIF.

      " Campo ja descartado numa tentativa anterior
      IF pv_ignora CS lv_cand.
        CONTINUE.
      ENDIF.

      " Candidato que nao existe na estrutura nao resolve nada
      UNASSIGN <lv_any>.
      ASSIGN COMPONENT lv_cand OF STRUCTURE is_est1 TO <lv_any>.
      IF sy-subrc <> 0.
        ASSIGN COMPONENT lv_cand OF STRUCTURE is_est2 TO <lv_any>.
      ENDIF.
      CHECK <lv_any> IS ASSIGNED.

      pv_campo = lv_cand.
      RETURN.

    ENDLOOP.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_ajusta_lgort  - deposito valido para o centro de destino
*&--------------------------------------------------------------------*
*& Deposito e cadastro por centro (T001L): o valor copiado da
*& referencia pode nao existir no destino. Nesse caso usa o deposito
*& informado na tela (P_LGORT), se ele existir no centro; senao deixa o
*& campo vazio - e o BAPI decide (se o campo for obrigatorio na selecao
*& de campos, a linha sai com erro, o que e a informacao correta).
*&--------------------------------------------------------------------*
FORM f_ajusta_lgort USING pv_werks TYPE any
                          pv_campo TYPE any
                 CHANGING cs_marc  TYPE any
                          cs_marcx TYPE any.

  DATA: lv_lgort TYPE lgort_d,
        lv_aux   TYPE lgort_d.

  FIELD-SYMBOLS <lv_val> TYPE any.

  ASSIGN COMPONENT pv_campo OF STRUCTURE cs_marc TO <lv_val>.
  CHECK sy-subrc = 0.
  CHECK <lv_val> IS NOT INITIAL.

  lv_lgort = <lv_val>.

  " Deposito da referencia existe no destino: nada a fazer
  SELECT SINGLE lgort FROM t001l INTO lv_aux
   WHERE werks = pv_werks
     AND lgort = lv_lgort.
  CHECK sy-subrc <> 0.

  " Deposito alternativo da tela, se existir nesse centro
  CLEAR lv_aux.
  IF p_lgort IS NOT INITIAL.
    SELECT SINGLE lgort FROM t001l INTO lv_aux
     WHERE werks = pv_werks
       AND lgort = p_lgort.
    IF sy-subrc <> 0.
      CLEAR lv_aux.
    ENDIF.
  ENDIF.

  IF lv_aux IS NOT INITIAL.
    <lv_val> = lv_aux.
  ELSE.
    CLEAR <lv_val>.
    PERFORM f_limpa_campo USING pv_campo CHANGING cs_marcx.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_valor_alt  - valor alternativo informado na tela
*&--------------------------------------------------------------------*
*& Valor de customizing por centro que nao existe no destino: quando o
*& campo e obrigatorio na selecao de campos, descartar nao resolve (o
*& BAPI recusa por campo vazio). Aqui vem o valor informado na tela para
*& esses campos. Cada campo e tentado uma vez so (PV_TENT).
*&--------------------------------------------------------------------*
FORM f_valor_alt USING    pv_campo TYPE any
                          pv_tent  TYPE any
                 CHANGING pv_valor TYPE any.

  CLEAR pv_valor.

  " Alternativa desse campo ja foi tentada
  IF pv_tent CS pv_campo.
    RETURN.
  ENDIF.

  CASE pv_campo.
    WHEN 'ISS_ST_LOC' OR 'SLOC_EXPRC'.   "deposito
      pv_valor = p_lgort.
    WHEN 'SM_KEY'.                       "chave de prazos
      pv_valor = p_fhori.
  ENDCASE.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_seta_campo  - grava um valor no par de estruturas do BAPI
*&--------------------------------------------------------------------*
FORM f_seta_campo USING    pv_campo TYPE any
                           pv_valor TYPE any
                  CHANGING cs_dados TYPE any
                           cs_dadox TYPE any.

  FIELD-SYMBOLS <lv_v> TYPE any.

  ASSIGN COMPONENT pv_campo OF STRUCTURE cs_dados TO <lv_v>.
  IF sy-subrc = 0.
    <lv_v> = pv_valor.
  ENDIF.

  ASSIGN COMPONENT pv_campo OF STRUCTURE cs_dadox TO <lv_v>.
  IF sy-subrc = 0.
    <lv_v> = 'X'.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_marca_msg  - marca na mensagem o que foi feito com os campos
*&--------------------------------------------------------------------*
*& Vai no inicio da mensagem de proposito: a coluna e larga e o texto
*& do BAPI costuma ficar cortado na tela.
*&--------------------------------------------------------------------*
FORM f_marca_msg USING    pv_txt   TYPE any
                          pv_lista TYPE any
                 CHANGING pv_msg   TYPE any.

  DATA lv_txt TYPE c LENGTH 220.

  CHECK pv_lista IS NOT INITIAL.

  CONCATENATE '(' pv_txt pv_lista ')' INTO lv_txt SEPARATED BY space.
  CONCATENATE lv_txt pv_msg INTO lv_txt SEPARATED BY space.
  pv_msg = lv_txt.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_campo_extra  - suspeitos p/ recusa que nao cita campo
*&--------------------------------------------------------------------*
*& Algumas recusas nao trazem nome de campo nenhum. E o caso de "Area de
*& avaliacao XXXX ainda nao esta produtiva", que aparece quando os campos
*& de ledger de material (MLAST / MLMAA) sao enviados para uma area de
*& avaliacao onde o ML nao foi iniciado (CKMSTART). Aqui esses campos
*& sao sugeridos para a chamada ser repetida sem eles.
*&
*& Se o erro nao for so por causa dos campos de ML - a area de avaliacao
*& realmente nao aceitar visao contabil - a linha continua com erro, o
*& que e a informacao correta: falta iniciar o ML no centro.
*&--------------------------------------------------------------------*
FORM f_campo_extra USING    pt_msg    TYPE STANDARD TABLE
                            pv_ignora TYPE any
                   CHANGING pv_campo  TYPE any.

  DATA: ls_msg TYPE bapi_matreturn2,
        lv_txt TYPE c LENGTH 220,
        lv_ml  TYPE c LENGTH 1.

  CLEAR pv_campo.

  LOOP AT pt_msg INTO ls_msg.

    CHECK ls_msg-type CA 'EA'.

    lv_txt = ls_msg-message.
    TRANSLATE lv_txt TO UPPER CASE.

    " PT: "Area de avaliacao BS20 ainda nao esta produtiva"
    " EN: "Valuation area BS20 is not yet productive"
    IF ( lv_txt CS 'AVALIA' OR lv_txt CS 'VALUATION' )
       AND ( lv_txt CS 'PRODUTIV' OR lv_txt CS 'PRODUCTIVE' ).
      lv_ml = 'X'.
      EXIT.
    ENDIF.

  ENDLOOP.

  CHECK lv_ml = 'X'.

  IF NOT pv_ignora CS 'ML_ACTIVE'.
    pv_campo = 'ML_ACTIVE'.
  ELSEIF NOT pv_ignora CS 'ML_SETTLE'.
    pv_campo = 'ML_SETTLE'.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_map_para  - campo da tabela -> campo do BAPI pelo de-para
*&--------------------------------------------------------------------*
FORM f_map_para USING    pv_de   TYPE any
                CHANGING pv_para TYPE any.

  DATA ls_map TYPE ty_map.

  CLEAR pv_para.

  READ TABLE gt_map_marc INTO ls_map WITH KEY de = pv_de.
  IF sy-subrc <> 0.
    READ TABLE gt_map_mbew INTO ls_map WITH KEY de = pv_de.
  ENDIF.
  IF sy-subrc <> 0.
    READ TABLE gt_map_mvke INTO ls_map WITH KEY de = pv_de.
  ENDIF.

  IF sy-subrc = 0.
    pv_para = ls_map-para.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_corta_nome  - deixa so o nome do campo (corta no 1o separador)
*&--------------------------------------------------------------------*
FORM f_corta_nome CHANGING pv_txt TYPE any.

  DATA: lv_txt TYPE c LENGTH 220,
        lv_c   TYPE c LENGTH 1,
        lv_i   TYPE i,
        lv_pos TYPE i,
        lv_len TYPE i.

  lv_txt = pv_txt.
  lv_len = strlen( lv_txt ).

  DO lv_len TIMES.
    lv_i = sy-index - 1.
    lv_c = lv_txt+lv_i(1).
    IF NOT lv_c CA c_nome.
      EXIT.
    ENDIF.
    lv_pos = sy-index.
  ENDDO.

  IF lv_pos > 0.
    pv_txt = lv_txt(lv_pos).
  ELSE.
    CLEAR pv_txt.
  ENDIF.

ENDFORM.

"======================================================================
" CLIENTE
"======================================================================
*&--------------------------------------------------------------------*
*& FORM f_le_cliente  - le clientes, referencias e destinos
*&--------------------------------------------------------------------*
FORM f_le_cliente.

  SELECT kunnr name1 ktokd loevm
    FROM kna1
    INTO TABLE gt_kna1
   WHERE kunnr IN s_kunnr.

  IF gt_kna1 IS INITIAL.
    MESSAGE 'Nenhum cliente encontrado com a selecao informada.' TYPE 'S'
      DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  DELETE gt_kna1 WHERE loevm = 'X'.
  IF gt_kna1 IS INITIAL.
    MESSAGE 'Todos os clientes selecionados estao marcados p/ eliminacao.'
      TYPE 'S' DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  SORT gt_kna1 BY kunnr.

  SELECT * FROM knb1
    INTO TABLE gt_knb1
    FOR ALL ENTRIES IN gt_kna1
   WHERE kunnr = gt_kna1-kunnr.

  SELECT * FROM knvv
    INTO TABLE gt_knvv
    FOR ALL ENTRIES IN gt_kna1
   WHERE kunnr = gt_kna1-kunnr.

  IF p_cparc = 'X' AND p_rvkoc IS NOT INITIAL.
    SELECT * FROM knvp
      INTO TABLE gt_knvp
      FOR ALL ENTRIES IN gt_kna1
     WHERE kunnr = gt_kna1-kunnr
       AND vkorg = p_rvkoc
       AND vtweg = p_rvtwc
       AND spart = p_rsprc.
  ENDIF.

  " --- Empresas de destino ---
  IF p_rbukc IS NOT INITIAL.
    SELECT bukrs butxt FROM t001
      INTO TABLE gt_bdest
     WHERE bukrs IN s_cbukr.
    DELETE gt_bdest WHERE bukrs = p_rbukc.
  ENDIF.

  " --- Areas de vendas de destino ---
  IF p_rvkoc IS NOT INITIAL.
    SELECT vkorg vtweg spart FROM tvta
      INTO TABLE gt_adest
     WHERE vkorg IN s_cvkor
       AND vtweg IN s_cvtwe
       AND spart IN s_cspar.

    SORT gt_adest BY vkorg vtweg spart.
    DELETE ADJACENT DUPLICATES FROM gt_adest COMPARING vkorg vtweg spart.
    DELETE gt_adest WHERE vkorg = p_rvkoc
                      AND vtweg = p_rvtwc
                      AND spart = p_rsprc.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_proc_cliente  - loop cliente x destino
*&--------------------------------------------------------------------*
FORM f_proc_cliente.

  DATA: ls_kna1  TYPE ty_kna1,
        ls_bdest TYPE ty_bukrs,
        ls_adest TYPE ty_area.

  LOOP AT gt_kna1 INTO ls_kna1.

    IF p_rbukc IS NOT INITIAL.
      LOOP AT gt_bdest INTO ls_bdest.
        PERFORM f_cli_empresa USING ls_kna1 ls_bdest.
      ENDLOOP.
    ENDIF.

    IF p_rvkoc IS NOT INITIAL.
      LOOP AT gt_adest INTO ls_adest.
        PERFORM f_cli_vendas USING ls_kna1 ls_adest.
      ENDLOOP.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_cli_empresa  - expande o cliente a uma empresa (KNB1)
*&--------------------------------------------------------------------*
FORM f_cli_empresa USING ps_kna1  TYPE ty_kna1
                         ps_bdest TYPE ty_bukrs.

  DATA: ls_cust   TYPE cmds_ei_extern,
        ls_ref    TYPE knb1,
        ls_exi    TYPE knb1,
        lv_status TYPE c LENGTH 1,
        lv_msg    TYPE c LENGTH 220.

  DATA ls_comp LIKE LINE OF ls_cust-company_data-company.

  " --- Referencia ---
  READ TABLE gt_knb1 INTO ls_ref
    WITH KEY kunnr = ps_kna1-kunnr
             bukrs = p_rbukc.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukc
                        'E'
                        'Cliente nao existe na empresa de referencia.'.
    RETURN.
  ENDIF.

  " --- Ja existe? ---
  READ TABLE gt_knb1 INTO ls_exi
    WITH KEY kunnr = ps_kna1-kunnr
             bukrs = ps_bdest-bukrs.
  IF sy-subrc = 0 AND p_sobre IS INITIAL.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukc
                        'I'
                        'Cliente ja existe na empresa - nada foi feito.'.
    RETURN.
  ENDIF.

  " --- Autorizacao ---
  AUTHORITY-CHECK OBJECT 'F_KNA1_BUK'
           ID 'ACTVT' FIELD '01'
           ID 'BUKRS' FIELD ps_bdest-bukrs.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukc
                        'E'
                        'Sem autorizacao (F_KNA1_BUK) para a empresa de destino.'.
    RETURN.
  ENDIF.

  " --- Monta a estrutura da API ---
  ls_cust-header-object_instance-kunnr = ps_kna1-kunnr.
  ls_cust-header-object_task           = 'U'.   "cliente ja existe

  ls_comp-task           = 'I'.
  ls_comp-data_key-bukrs = ps_bdest-bukrs.

  MOVE-CORRESPONDING ls_ref TO ls_comp-data.
  PERFORM f_limpa_campo USING 'KUNNR' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'BUKRS' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'ERDAT' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'ERNAM' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'LOEVM' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'SPERR' CHANGING ls_comp-data.

  PERFORM f_marca_x USING ls_comp-data CHANGING ls_comp-datax.

  APPEND ls_comp TO ls_cust-company_data-company.

  PERFORM f_cli_call USING ls_cust CHANGING lv_status lv_msg.

  PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                      'Empresa' ps_bdest-bukrs ps_bdest-butxt
                      'Dados de empresa' p_rbukc
                      lv_status lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_cli_vendas  - expande o cliente a uma area de vendas (KNVV)
*&--------------------------------------------------------------------*
FORM f_cli_vendas USING ps_kna1  TYPE ty_kna1
                        ps_adest TYPE ty_area.

  DATA: ls_cust   TYPE cmds_ei_extern,
        ls_ref    TYPE knvv,
        ls_exi    TYPE knvv,
        ls_knvp   TYPE knvp,
        lv_status TYPE c LENGTH 1,
        lv_msg    TYPE c LENGTH 220,
        lv_dest   TYPE c LENGTH 30,
        lv_orig   TYPE c LENGTH 30,
        lv_vis    TYPE c LENGTH 30.

  DATA ls_sale LIKE LINE OF ls_cust-sales_data-sales.
  DATA ls_func LIKE LINE OF ls_sale-functions-functions.

  FIELD-SYMBOLS: <lv_part>  TYPE any,
                 <lv_partx> TYPE any.

  CONCATENATE ps_adest-vkorg '/' ps_adest-vtweg '/' ps_adest-spart
         INTO lv_dest.
  CONCATENATE p_rvkoc '/' p_rvtwc '/' p_rsprc INTO lv_orig.

  IF p_cparc = 'X'.
    lv_vis = 'Vendas + func.parceiro'.
  ELSE.
    lv_vis = 'Area de vendas'.
  ENDIF.

  " --- Referencia ---
  READ TABLE gt_knvv INTO ls_ref
    WITH KEY kunnr = ps_kna1-kunnr
             vkorg = p_rvkoc
             vtweg = p_rvtwc
             spart = p_rsprc.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Area de vendas' lv_dest space
                        lv_vis lv_orig
                        'E'
                        'Cliente nao existe na area de vendas de referencia.'.
    RETURN.
  ENDIF.

  " --- Ja existe? ---
  READ TABLE gt_knvv INTO ls_exi
    WITH KEY kunnr = ps_kna1-kunnr
             vkorg = ps_adest-vkorg
             vtweg = ps_adest-vtweg
             spart = ps_adest-spart.
  IF sy-subrc = 0 AND p_sobre IS INITIAL.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Area de vendas' lv_dest space
                        lv_vis lv_orig
                        'I'
                        'Cliente ja existe na area de vendas - nada foi feito.'.
    RETURN.
  ENDIF.

  " --- Autorizacao ---
  AUTHORITY-CHECK OBJECT 'V_KNA1_VKO'
           ID 'ACTVT' FIELD '01'
           ID 'VKORG' FIELD ps_adest-vkorg
           ID 'VTWEG' FIELD ps_adest-vtweg
           ID 'SPART' FIELD ps_adest-spart.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                        'Area de vendas' lv_dest space
                        lv_vis lv_orig
                        'E'
                        'Sem autorizacao (V_KNA1_VKO) para a area de vendas.'.
    RETURN.
  ENDIF.

  " --- Monta a estrutura da API ---
  ls_cust-header-object_instance-kunnr = ps_kna1-kunnr.
  ls_cust-header-object_task           = 'U'.

  ls_sale-task           = 'I'.
  ls_sale-data_key-vkorg = ps_adest-vkorg.
  ls_sale-data_key-vtweg = ps_adest-vtweg.
  ls_sale-data_key-spart = ps_adest-spart.

  MOVE-CORRESPONDING ls_ref TO ls_sale-data.
  PERFORM f_limpa_campo USING 'KUNNR' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'VKORG' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'VTWEG' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'SPART' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'ERDAT' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'ERNAM' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'LOEVM' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'AUFSD' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'LIFSD' CHANGING ls_sale-data.
  PERFORM f_limpa_campo USING 'FAKSD' CHANGING ls_sale-data.

  PERFORM f_marca_x USING ls_sale-data CHANGING ls_sale-datax.

  " --- Funcoes de parceiro (KNVP) ---
  IF p_cparc = 'X'.
    LOOP AT gt_knvp INTO ls_knvp WHERE kunnr = ps_kna1-kunnr.

      CLEAR ls_func.
      ls_func-task           = 'I'.
      ls_func-data_key-parvw = ls_knvp-parvw.
      ls_func-data_key-parza = ls_knvp-parza.

      UNASSIGN: <lv_part>, <lv_partx>.
      ASSIGN COMPONENT 'PARTNER' OF STRUCTURE ls_func-data  TO <lv_part>.
      ASSIGN COMPONENT 'PARTNER' OF STRUCTURE ls_func-datax TO <lv_partx>.

      IF <lv_part> IS ASSIGNED.
        <lv_part> = ls_knvp-kunn2.
        IF <lv_partx> IS ASSIGNED.
          <lv_partx> = 'X'.
        ENDIF.
      ENDIF.

      APPEND ls_func TO ls_sale-functions-functions.

    ENDLOOP.
  ENDIF.

  APPEND ls_sale TO ls_cust-sales_data-sales.

  PERFORM f_cli_call USING ls_cust CHANGING lv_status lv_msg.

  PERFORM f_log USING c_cli ps_kna1-kunnr ps_kna1-name1
                      'Area de vendas' lv_dest space
                      lv_vis lv_orig
                      lv_status lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_cli_call  - chama a API de cadastro de clientes
*&--------------------------------------------------------------------*
FORM f_cli_call USING ps_cust   TYPE cmds_ei_extern
             CHANGING pv_status TYPE any
                      pv_msg    TYPE any.

  DATA: ls_main   TYPE cmds_ei_main,
        ls_ok     TYPE cmds_ei_main,
        ls_bad    TYPE cmds_ei_main,
        ls_msg_ok TYPE cvis_message,
        ls_msg_ko TYPE cvis_message,
        lv_test   TYPE boole_d,
        lv_txt    TYPE c LENGTH 220.

  DATA ls_ret LIKE LINE OF ls_msg_ko-messages.

  CLEAR: pv_status, pv_msg.

  APPEND ps_cust TO ls_main-customers.

  IF p_teste = 'X'.
    lv_test = 'X'.
  ENDIF.

  CALL METHOD cmd_ei_api=>initialize.

  CALL METHOD cmd_ei_api=>maintain_bapi
    EXPORTING
      iv_test_run              = lv_test
      iv_collect_messages      = 'X'
      is_master_data           = ls_main
    IMPORTING
      es_master_data_correct   = ls_ok
      es_message_correct       = ls_msg_ok
      es_master_data_defective = ls_bad
      es_message_defective     = ls_msg_ko.

  " Mensagens de erro
  LOOP AT ls_msg_ko-messages INTO ls_ret.
    IF lv_txt IS INITIAL.
      lv_txt = ls_ret-message.
    ELSE.
      CONCATENATE lv_txt ' | ' ls_ret-message INTO lv_txt.
    ENDIF.
  ENDLOOP.

  IF ls_msg_ko-is_error = 'X' OR lv_txt IS NOT INITIAL.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    pv_status = 'E'.
    pv_msg    = lv_txt.
    RETURN.
  ENDIF.

  " Mensagens informativas do lado correto
  LOOP AT ls_msg_ok-messages INTO ls_ret.
    IF lv_txt IS INITIAL.
      lv_txt = ls_ret-message.
    ELSE.
      CONCATENATE lv_txt ' | ' ls_ret-message INTO lv_txt.
    ENDIF.
  ENDLOOP.

  IF lv_test = 'X'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    pv_status = 'W'.
    IF lv_txt IS INITIAL.
      lv_txt = 'Simulacao OK - nada gravado.'.
    ENDIF.
  ELSE.
    CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
      EXPORTING
        wait = 'X'.
    pv_status = 'S'.
    IF lv_txt IS INITIAL.
      lv_txt = 'Expansao gravada com sucesso.'.
    ENDIF.
  ENDIF.

  pv_msg = lv_txt.

ENDFORM.

"======================================================================
" FORNECEDOR
"======================================================================
*&--------------------------------------------------------------------*
*& FORM f_le_fornecedor  - le fornecedores, referencias e destinos
*&--------------------------------------------------------------------*
FORM f_le_fornecedor.

  SELECT lifnr name1 ktokk loevm
    FROM lfa1
    INTO TABLE gt_lfa1
   WHERE lifnr IN s_lifnr.

  IF gt_lfa1 IS INITIAL.
    MESSAGE 'Nenhum fornecedor encontrado com a selecao informada.' TYPE 'S'
      DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  DELETE gt_lfa1 WHERE loevm = 'X'.
  IF gt_lfa1 IS INITIAL.
    MESSAGE 'Todos os fornecedores selecionados estao marcados p/ eliminacao.'
      TYPE 'S' DISPLAY LIKE 'E'.
    RETURN.
  ENDIF.

  SORT gt_lfa1 BY lifnr.

  SELECT * FROM lfb1
    INTO TABLE gt_lfb1
    FOR ALL ENTRIES IN gt_lfa1
   WHERE lifnr = gt_lfa1-lifnr.

  SELECT * FROM lfm1
    INTO TABLE gt_lfm1
    FOR ALL ENTRIES IN gt_lfa1
   WHERE lifnr = gt_lfa1-lifnr.

  " --- Empresas de destino ---
  IF p_rbukf IS NOT INITIAL.
    SELECT bukrs butxt FROM t001
      INTO TABLE gt_bdest
     WHERE bukrs IN s_fbukr.
    DELETE gt_bdest WHERE bukrs = p_rbukf.
  ENDIF.

  " --- Organizacoes de compras de destino ---
  IF p_rekof IS NOT INITIAL.
    SELECT ekorg ekotx FROM t024e
      INTO TABLE gt_edest
     WHERE ekorg IN s_ekorg.
    DELETE gt_edest WHERE ekorg = p_rekof.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_proc_fornecedor  - loop fornecedor x destino
*&--------------------------------------------------------------------*
FORM f_proc_fornecedor.

  DATA: ls_lfa1  TYPE ty_lfa1,
        ls_bdest TYPE ty_bukrs,
        ls_edest TYPE ty_ekorg.

  LOOP AT gt_lfa1 INTO ls_lfa1.

    IF p_rbukf IS NOT INITIAL.
      LOOP AT gt_bdest INTO ls_bdest.
        PERFORM f_for_empresa USING ls_lfa1 ls_bdest.
      ENDLOOP.
    ENDIF.

    IF p_rekof IS NOT INITIAL.
      LOOP AT gt_edest INTO ls_edest.
        PERFORM f_for_compras USING ls_lfa1 ls_edest.
      ENDLOOP.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_for_empresa  - expande o fornecedor a uma empresa (LFB1)
*&--------------------------------------------------------------------*
FORM f_for_empresa USING ps_lfa1  TYPE ty_lfa1
                         ps_bdest TYPE ty_bukrs.

  DATA: ls_vend   TYPE vmds_ei_extern,
        ls_ref    TYPE lfb1,
        ls_exi    TYPE lfb1,
        lv_status TYPE c LENGTH 1,
        lv_msg    TYPE c LENGTH 220.

  DATA ls_comp LIKE LINE OF ls_vend-company_data-company.

  " --- Referencia ---
  READ TABLE gt_lfb1 INTO ls_ref
    WITH KEY lifnr = ps_lfa1-lifnr
             bukrs = p_rbukf.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukf
                        'E'
                        'Fornecedor nao existe na empresa de referencia.'.
    RETURN.
  ENDIF.

  " --- Ja existe? ---
  READ TABLE gt_lfb1 INTO ls_exi
    WITH KEY lifnr = ps_lfa1-lifnr
             bukrs = ps_bdest-bukrs.
  IF sy-subrc = 0 AND p_sobre IS INITIAL.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukf
                        'I'
                        'Fornecedor ja existe na empresa - nada foi feito.'.
    RETURN.
  ENDIF.

  " --- Autorizacao ---
  AUTHORITY-CHECK OBJECT 'F_LFA1_BUK'
           ID 'ACTVT' FIELD '01'
           ID 'BUKRS' FIELD ps_bdest-bukrs.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Empresa' ps_bdest-bukrs ps_bdest-butxt
                        'Dados de empresa' p_rbukf
                        'E'
                        'Sem autorizacao (F_LFA1_BUK) para a empresa de destino.'.
    RETURN.
  ENDIF.

  " --- Monta a estrutura da API ---
  ls_vend-header-object_instance-lifnr = ps_lfa1-lifnr.
  ls_vend-header-object_task           = 'U'.

  ls_comp-task           = 'I'.
  ls_comp-data_key-bukrs = ps_bdest-bukrs.

  MOVE-CORRESPONDING ls_ref TO ls_comp-data.
  PERFORM f_limpa_campo USING 'LIFNR' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'BUKRS' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'ERDAT' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'ERNAM' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'LOEVM' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'SPERR' CHANGING ls_comp-data.
  PERFORM f_limpa_campo USING 'SPERZ' CHANGING ls_comp-data.

  PERFORM f_marca_x USING ls_comp-data CHANGING ls_comp-datax.

  APPEND ls_comp TO ls_vend-company_data-company.

  PERFORM f_for_call USING ls_vend CHANGING lv_status lv_msg.

  PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                      'Empresa' ps_bdest-bukrs ps_bdest-butxt
                      'Dados de empresa' p_rbukf
                      lv_status lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_for_compras - expande o fornecedor a uma org.compras (LFM1)
*&--------------------------------------------------------------------*
FORM f_for_compras USING ps_lfa1  TYPE ty_lfa1
                         ps_edest TYPE ty_ekorg.

  DATA: ls_vend   TYPE vmds_ei_extern,
        ls_ref    TYPE lfm1,
        ls_exi    TYPE lfm1,
        lv_status TYPE c LENGTH 1,
        lv_msg    TYPE c LENGTH 220.

  DATA ls_pur LIKE LINE OF ls_vend-purchasing_data-purchasing.

  " --- Referencia ---
  READ TABLE gt_lfm1 INTO ls_ref
    WITH KEY lifnr = ps_lfa1-lifnr
             ekorg = p_rekof.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Org. compras' ps_edest-ekorg ps_edest-ekotx
                        'Dados de compras' p_rekof
                        'E'
                        'Fornecedor nao existe na org.compras de referencia.'.
    RETURN.
  ENDIF.

  " --- Ja existe? ---
  READ TABLE gt_lfm1 INTO ls_exi
    WITH KEY lifnr = ps_lfa1-lifnr
             ekorg = ps_edest-ekorg.
  IF sy-subrc = 0 AND p_sobre IS INITIAL.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Org. compras' ps_edest-ekorg ps_edest-ekotx
                        'Dados de compras' p_rekof
                        'I'
                        'Fornecedor ja existe na org.compras - nada foi feito.'.
    RETURN.
  ENDIF.

  " --- Autorizacao ---
  AUTHORITY-CHECK OBJECT 'M_LFM1_EKO'
           ID 'ACTVT' FIELD '01'
           ID 'EKORG' FIELD ps_edest-ekorg.
  IF sy-subrc <> 0.
    PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                        'Org. compras' ps_edest-ekorg ps_edest-ekotx
                        'Dados de compras' p_rekof
                        'E'
                        'Sem autorizacao (M_LFM1_EKO) para a org.compras.'.
    RETURN.
  ENDIF.

  " --- Monta a estrutura da API ---
  ls_vend-header-object_instance-lifnr = ps_lfa1-lifnr.
  ls_vend-header-object_task           = 'U'.

  ls_pur-task           = 'I'.
  ls_pur-data_key-ekorg = ps_edest-ekorg.

  MOVE-CORRESPONDING ls_ref TO ls_pur-data.
  PERFORM f_limpa_campo USING 'LIFNR' CHANGING ls_pur-data.
  PERFORM f_limpa_campo USING 'EKORG' CHANGING ls_pur-data.
  PERFORM f_limpa_campo USING 'ERDAT' CHANGING ls_pur-data.
  PERFORM f_limpa_campo USING 'ERNAM' CHANGING ls_pur-data.
  PERFORM f_limpa_campo USING 'LOEVM' CHANGING ls_pur-data.
  PERFORM f_limpa_campo USING 'SPERM' CHANGING ls_pur-data.

  PERFORM f_marca_x USING ls_pur-data CHANGING ls_pur-datax.

  APPEND ls_pur TO ls_vend-purchasing_data-purchasing.

  PERFORM f_for_call USING ls_vend CHANGING lv_status lv_msg.

  PERFORM f_log USING c_for ps_lfa1-lifnr ps_lfa1-name1
                      'Org. compras' ps_edest-ekorg ps_edest-ekotx
                      'Dados de compras' p_rekof
                      lv_status lv_msg.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_for_call  - chama a API de cadastro de fornecedores
*&--------------------------------------------------------------------*
FORM f_for_call USING ps_vend   TYPE vmds_ei_extern
             CHANGING pv_status TYPE any
                      pv_msg    TYPE any.

  DATA: ls_main   TYPE vmds_ei_main,
        ls_ok     TYPE vmds_ei_main,
        ls_bad    TYPE vmds_ei_main,
        ls_msg_ok TYPE cvis_message,
        ls_msg_ko TYPE cvis_message,
        lv_test   TYPE boole_d,
        lv_txt    TYPE c LENGTH 220.

  DATA ls_ret LIKE LINE OF ls_msg_ko-messages.

  CLEAR: pv_status, pv_msg.

  APPEND ps_vend TO ls_main-vendors.

  IF p_teste = 'X'.
    lv_test = 'X'.
  ENDIF.

  CALL METHOD vmd_ei_api=>initialize.

  CALL METHOD vmd_ei_api=>maintain_bapi
    EXPORTING
      iv_test_run              = lv_test
      iv_collect_messages      = 'X'
      is_master_data           = ls_main
    IMPORTING
      es_master_data_correct   = ls_ok
      es_message_correct       = ls_msg_ok
      es_master_data_defective = ls_bad
      es_message_defective     = ls_msg_ko.

  LOOP AT ls_msg_ko-messages INTO ls_ret.
    IF lv_txt IS INITIAL.
      lv_txt = ls_ret-message.
    ELSE.
      CONCATENATE lv_txt ' | ' ls_ret-message INTO lv_txt.
    ENDIF.
  ENDLOOP.

  IF ls_msg_ko-is_error = 'X' OR lv_txt IS NOT INITIAL.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    pv_status = 'E'.
    pv_msg    = lv_txt.
    RETURN.
  ENDIF.

  LOOP AT ls_msg_ok-messages INTO ls_ret.
    IF lv_txt IS INITIAL.
      lv_txt = ls_ret-message.
    ELSE.
      CONCATENATE lv_txt ' | ' ls_ret-message INTO lv_txt.
    ENDIF.
  ENDLOOP.

  IF lv_test = 'X'.
    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
    pv_status = 'W'.
    IF lv_txt IS INITIAL.
      lv_txt = 'Simulacao OK - nada gravado.'.
    ENDIF.
  ELSE.
    CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
      EXPORTING
        wait = 'X'.
    pv_status = 'S'.
    IF lv_txt IS INITIAL.
      lv_txt = 'Expansao gravada com sucesso.'.
    ENDIF.
  ENDIF.

  pv_msg = lv_txt.

ENDFORM.

"======================================================================
" LOG E SAIDA
"======================================================================
*&--------------------------------------------------------------------*
*& FORM f_log  - inclui uma linha no log de execucao
*&--------------------------------------------------------------------*
FORM f_log USING pv_tipo   TYPE any
                 pv_obj    TYPE any
                 pv_desc   TYPE any
                 pv_dtipo  TYPE any
                 pv_dest   TYPE any
                 pv_ddesc  TYPE any
                 pv_visoes TYPE any
                 pv_orig   TYPE any
                 pv_stat   TYPE any
                 pv_msg    TYPE any.

  CLEAR gs_log.

  gs_log-tipo     = pv_tipo.
  gs_log-objeto   = pv_obj.
  gs_log-descr    = pv_desc.
  gs_log-dtipo    = pv_dtipo.
  gs_log-destino  = pv_dest.
  gs_log-ddescr   = pv_ddesc.
  gs_log-visoes   = pv_visoes.
  gs_log-origem   = pv_orig.
  gs_log-status   = pv_stat.
  gs_log-mensagem = pv_msg.

  " Material sai sem os zeros a esquerda
  IF gs_log-tipo = c_mat.
    SHIFT gs_log-objeto LEFT DELETING LEADING '0'.
  ENDIF.

  CASE gs_log-status.
    WHEN 'S'.                          "gravado
      gs_log-icone = icon_green_light.
      gs_log-stxt  = 'Expandido'.
      ADD 1 TO gv_ok.
    WHEN 'E'.                          "erro
      gs_log-icone = icon_red_light.
      gs_log-stxt  = 'Erro'.
      ADD 1 TO gv_erro.
    WHEN 'I'.                          "ja existia - nao mexeu
      gs_log-icone = icon_information.
      gs_log-stxt  = 'Ja existia'.
      ADD 1 TO gv_ign.
    WHEN 'N'.                          "chamada aceita, nada mudou
      gs_log-icone = icon_information.
      gs_log-stxt  = 'Nada a fazer'.
      ADD 1 TO gv_ign.
    WHEN OTHERS.                       "simulado ('W')
      gs_log-icone = icon_yellow_light.
      gs_log-stxt  = 'Simulado'.
      ADD 1 TO gv_sim.
  ENDCASE.

  APPEND gs_log TO gt_log.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_exibe_alv  - log de execucao em ALV
*&--------------------------------------------------------------------*
FORM f_exibe_alv.

  DATA: lo_cols   TYPE REF TO cl_salv_columns_table,
        lo_col    TYPE REF TO cl_salv_column_table,
        lo_funcs  TYPE REF TO cl_salv_functions_list,
        lo_layout TYPE REF TO cl_salv_layout,
        lo_disp   TYPE REF TO cl_salv_display_settings,
        lo_sel    TYPE REF TO cl_salv_selections,
        lo_events TYPE REF TO cl_salv_events_table,
        ls_key    TYPE salv_s_layout_key,
        lv_titulo TYPE lvc_title,
        lv_ok     TYPE c LENGTH 10,
        lv_er     TYPE c LENGTH 10,
        lv_si     TYPE c LENGTH 10,
        lv_ig     TYPE c LENGTH 10,
        lx_msg    TYPE REF TO cx_salv_msg.

  IF gt_log IS INITIAL.
    MESSAGE 'Nada foi processado - verifique a selecao informada.' TYPE 'S'
      DISPLAY LIKE 'W'.
    RETURN.
  ENDIF.

  TRY.
      cl_salv_table=>factory(
        IMPORTING r_salv_table = go_alv
        CHANGING  t_table      = gt_log ).

      lo_funcs = go_alv->get_functions( ).
      lo_funcs->set_all( abap_true ).

      lo_layout = go_alv->get_layout( ).
      ls_key-report = sy-repid.
      lo_layout->set_key( ls_key ).
      lo_layout->set_save_restriction( if_salv_c_layout=>restrict_none ).
      IF p_vari IS NOT INITIAL.
        lo_layout->set_initial_layout( p_vari ).
      ENDIF.

      lo_disp = go_alv->get_display_settings( ).

      WRITE gv_ok   TO lv_ok   LEFT-JUSTIFIED.
      WRITE gv_erro TO lv_er   LEFT-JUSTIFIED.
      WRITE gv_sim  TO lv_si   LEFT-JUSTIFIED.
      WRITE gv_ign  TO lv_ig   LEFT-JUSTIFIED.

      " O titulo do ALV tem 70 caracteres: rotulos curtos para os
      " contadores nao serem cortados
      IF p_teste = 'X'.
        CONCATENATE 'ZMM122' c_vers 'SIMULACAO -'
                    'expandiria:' lv_si
                    '| erros:' lv_er
                    '| s/alterar:' lv_ig
               INTO lv_titulo SEPARATED BY space.
      ELSE.
        CONCATENATE 'ZMM122' c_vers '- expandidos:' lv_ok
                    '| erros:' lv_er
                    '| s/alterar:' lv_ig
               INTO lv_titulo SEPARATED BY space.
      ENDIF.
      lo_disp->set_list_header( lv_titulo ).
      lo_disp->set_striped_pattern( abap_true ).

      lo_sel = go_alv->get_selections( ).
      lo_sel->set_selection_mode( if_salv_c_selection_mode=>row_column ).

      lo_events = go_alv->get_event( ).
      SET HANDLER lcl_handler=>on_double_click FOR lo_events.

      lo_cols = go_alv->get_columns( ).
      lo_cols->set_optimize( abap_true ).

      TRY.
          lo_col ?= lo_cols->get_column( 'ICONE' ).
          lo_col->set_icon( if_salv_c_bool_sap=>true ).
        CATCH cx_root.                                 "#EC NO_HANDLER
      ENDTRY.

      PERFORM f_set_coluna USING lo_cols 'ICONE'    ' '                      ' '              ' '     4.
      PERFORM f_set_coluna USING lo_cols 'TIPO'     'Tipo de Objeto'         'Objeto'         'Obj'  12.
      PERFORM f_set_coluna USING lo_cols 'OBJETO'   'Material/Cliente/Forn.' 'Codigo'         'Cod'  18.
      PERFORM f_set_coluna USING lo_cols 'DESCR'    'Descricao do Objeto'    'Descricao'      'Des'  35.
      PERFORM f_set_coluna USING lo_cols 'DTIPO'    'Tipo do Destino'        'Tp.Destino'     'TpD'  16.
      PERFORM f_set_coluna USING lo_cols 'DESTINO'  'Destino da Expansao'    'Destino'        'Dst'  18.
      PERFORM f_set_coluna USING lo_cols 'DDESCR'   'Descricao do Destino'   'Descr.Destino'  'DsD'  30.
      PERFORM f_set_coluna USING lo_cols 'VISOES'   'Dados Copiados'         'Dados'          'Dad'  22.
      PERFORM f_set_coluna USING lo_cols 'ORIGEM'   'Referencia da Copia'    'Referencia'     'Ref'  18.
      PERFORM f_set_coluna USING lo_cols 'STXT'     'Resultado'              'Resultado'      'Res'  12.
      PERFORM f_set_coluna USING lo_cols 'MENSAGEM' 'Mensagem'               'Mensagem'       'Msg'  60.
      PERFORM f_set_coluna USING lo_cols 'STATUS'   'Status (S/E/W/I/N)'     'Status'         'St'    3.

      TRY.
          lo_col ?= lo_cols->get_column( 'STATUS' ).
          lo_col->set_technical( abap_true ).
        CATCH cx_root.                                 "#EC NO_HANDLER
      ENDTRY.

      go_alv->display( ).

    CATCH cx_salv_msg INTO lx_msg.
      MESSAGE lx_msg->get_text( ) TYPE 'E'.
  ENDTRY.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_diag_popup  - popup com os campos que nao serao copiados
*&--------------------------------------------------------------------*
*& Aparece antes do log so quando existe algum par sem par (montado em
*& f_check_maps). Depois de acertar todos os nomes o popup nao aparece
*& mais. Em job de fundo nao e exibido.
*&--------------------------------------------------------------------*
FORM f_diag_popup.

  DATA: lo_alv   TYPE REF TO cl_salv_table,
        lo_cols  TYPE REF TO cl_salv_columns_table,
        lo_col   TYPE REF TO cl_salv_column_table,
        lo_funcs TYPE REF TO cl_salv_functions_list,
        lo_disp  TYPE REF TO cl_salv_display_settings,
        lv_tit   TYPE lvc_title,
        lv_lin   TYPE i,
        lv_qtd   TYPE c LENGTH 10,
        lx_msg   TYPE REF TO cx_salv_msg.

  IF gt_diag IS INITIAL OR sy-batch IS NOT INITIAL.
    RETURN.
  ENDIF.

  TRY.
      cl_salv_table=>factory(
        IMPORTING r_salv_table = lo_alv
        CHANGING  t_table      = gt_diag ).

      lo_alv->set_screen_popup( start_column = 5
                                end_column   = 110
                                start_line   = 3
                                end_line     = 20 ).

      lo_funcs = lo_alv->get_functions( ).
      lo_funcs->set_all( abap_true ).

      DESCRIBE TABLE gt_diag LINES lv_lin.
      WRITE lv_lin TO lv_qtd LEFT-JUSTIFIED.
      CONCATENATE 'ZMM122' c_vers '- diagnostico do de-para:' lv_qtd
                  '(verde = corrigido pelo dicionario)'
             INTO lv_tit SEPARATED BY space.

      lo_disp = lo_alv->get_display_settings( ).
      lo_disp->set_list_header( lv_tit ).
      lo_disp->set_striped_pattern( abap_true ).

      lo_cols = lo_alv->get_columns( ).
      lo_cols->set_optimize( abap_true ).

      TRY.
          lo_col ?= lo_cols->get_column( 'ICONE' ).
          lo_col->set_icon( if_salv_c_bool_sap=>true ).
        CATCH cx_root.                                 "#EC NO_HANDLER
      ENDTRY.

      PERFORM f_set_coluna USING lo_cols 'ICONE'    ' '                ' '           ' '     4.
      PERFORM f_set_coluna USING lo_cols 'TABELA'   'Tabela/Estrutura' 'Tabela'      'Tab'  10.
      PERFORM f_set_coluna USING lo_cols 'DE'       'Campo da tabela'  'Campo tab.'  'Tab'  20.
      PERFORM f_set_coluna USING lo_cols 'PARA'     'Campo do BAPI'    'Campo BAPI'  'BAPI' 25.
      PERFORM f_set_coluna USING lo_cols 'SUGESTAO' 'Campo usado/sugerido' 'Sugestao' 'Sug' 30.
      PERFORM f_set_coluna USING lo_cols 'SITUACAO' 'Situacao'         'Situacao'    'Sit'  45.

      lo_alv->display( ).

    CATCH cx_salv_msg INTO lx_msg.
      MESSAGE lx_msg->get_text( ) TYPE 'S' DISPLAY LIKE 'W'.
  ENDTRY.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_f4_variante  - F4 da variante de layout do ALV
*&--------------------------------------------------------------------*
FORM f_f4_variante.

  DATA ls_vari TYPE disvariant.

  ls_vari-report = sy-repid.
  CALL FUNCTION 'REUSE_ALV_VARIANT_F4'
    EXPORTING
      is_variant = ls_vari
      i_save     = 'A'
    IMPORTING
      es_variant = ls_vari
    EXCEPTIONS
      not_found  = 1
      OTHERS     = 2.
  IF sy-subrc = 0.
    p_vari = ls_vari-variant.
  ENDIF.

ENDFORM.

*&--------------------------------------------------------------------*
*& FORM f_set_coluna  - textos e largura de uma coluna do ALV
*&--------------------------------------------------------------------*
FORM f_set_coluna USING po_cols TYPE REF TO cl_salv_columns_table
                        pv_name TYPE lvc_fname
                        pv_long TYPE any
                        pv_med  TYPE any
                        pv_shr  TYPE any
                        pv_len  TYPE i.

  DATA: lo_col TYPE REF TO cl_salv_column_table,
        lv_l   TYPE scrtext_l,
        lv_m   TYPE scrtext_m,
        lv_s   TYPE scrtext_s,
        lv_len TYPE lvc_outlen.

  lv_l   = pv_long.
  lv_m   = pv_med.
  lv_s   = pv_shr.
  lv_len = pv_len.

  TRY.
      lo_col ?= po_cols->get_column( pv_name ).
      lo_col->set_long_text( lv_l ).
      lo_col->set_medium_text( lv_m ).
      lo_col->set_short_text( lv_s ).
      lo_col->set_output_length( lv_len ).
    CATCH cx_root.                                     "#EC NO_HANDLER
  ENDTRY.

ENDFORM.

"======================================================================
" Implementacao da classe de eventos
"======================================================================
CLASS lcl_handler IMPLEMENTATION.

  METHOD on_double_click.

    DATA: ls_log   TYPE ty_log,
          lv_obj   TYPE c LENGTH 18,
          lv_werks TYPE werks_d.

    READ TABLE gt_log INTO ls_log INDEX row.
    CHECK sy-subrc = 0.

    lv_obj = ls_log-objeto.

    CASE ls_log-tipo.
      WHEN c_mat.
        SET PARAMETER ID 'MAT' FIELD lv_obj.
        " So faz sentido posicionar no centro quando o destino e centro
        IF ls_log-dtipo = 'Centro'.
          lv_werks = ls_log-destino.
          SET PARAMETER ID 'WRK' FIELD lv_werks.
        ENDIF.
        CALL TRANSACTION 'MM03' AND SKIP FIRST SCREEN.
      WHEN c_cli.
        SET PARAMETER ID 'KUN' FIELD lv_obj.
        CALL TRANSACTION 'XD03' AND SKIP FIRST SCREEN.
      WHEN c_for.
        SET PARAMETER ID 'LIF' FIELD lv_obj.
        CALL TRANSACTION 'XK03' AND SKIP FIRST SCREEN.
    ENDCASE.

  ENDMETHOD.

ENDCLASS.
