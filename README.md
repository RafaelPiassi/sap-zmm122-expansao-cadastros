# ZMM122 / ZMMR122 - Expansão de Material, Cliente e Fornecedor

**Desenvolvedor:** RPIASSI - Rafael Piassi

Transação para **expandir (estender) cadastros a novas organizações**, copiando
os dados de um registro de referência já existente:

| Modo | O que expande | Copiado de |
|---|---|---|
| **Material** | Centros (MARC/MBEW) e áreas de vendas (MVKE) | Centro de referência / área de vendas de referência |
| **Cliente** | Empresas (KNB1) e áreas de vendas (KNVV + KNVP) | Empresa e área de vendas de referência |
| **Fornecedor** | Empresas (LFB1) e organizações de compras (LFM1) | Empresa e org. de compras de referência |

Fonte: [ZMMR122.ABAP](ZMMR122.ABAP)

Toda gravação passa por **BAPI / API de cadastro** (nunca INSERT direto), para
respeitar validações, determinação de campos e log de alterações (CDHDR/CDPOS).

Existe o flag **Simulação**: com ele marcado o programa monta tudo, chama a
BAPI/API, mostra o resultado no ALV e faz `ROLLBACK` — nada é gravado. Por
definição do usuário ele **vem desmarcado** na tela (ver seção 2.1), ou seja, a
execução padrão grava.

---

## 1. Objetos a criar no SAP

| Objeto | Nome | Como criar |
|---|---|---|
| Programa | `ZMMR122` | SE38 → *Programa executável* |
| Transação | `ZMM122` | SE93 → *Report transaction* → programa `ZMMR122`, tela de seleção `1000` |

Texto sugerido da transação: `Expansão de Material / Cliente / Fornecedor`.
Título do programa: `Expansão de Cadastros - Centros, Empresas e Áreas`.

Não há tabela Z, estrutura DDIC, GUI status nem Smartform a criar — o programa
usa apenas objetos padrão.

---

## 2. Textos de seleção (SE38 → Ir para → Textos de seleção)

São 36 campos. A SE38 mostra em ordem alfabética — a lista abaixo está na
mesma ordem, é só descer preenchendo. Limite de 30 caracteres por texto.

| Nome | Texto |
|---|---|
| `P_CLI` | Expandir CLIENTE |
| `P_CPARC` | Copiar funções de parceiro |
| `P_FHORI` | Chave prazos alternat. |
| `P_LGORT` | Depósito alternat.destino |
| `P_FOR` | Expandir FORNECEDOR |
| `P_MAT` | Expandir MATERIAL |
| `P_RBUKC` | Empresa de referência |
| `P_RBUKF` | Empresa de referência |
| `P_REKOF` | Org.compras de referência |
| `P_RSPRC` | Setor ativid.de referência |
| `P_RVKOC` | Org.vendas de referência |
| `P_RVKOR` | Org.vendas de referência |
| `P_RVTWC` | Canal distrib.de referência |
| `P_RVTWE` | Canal distrib.de referência |
| `P_RWERK` | Centro de REFERÊNCIA |
| `P_SOBRE` | Atualizar se já existir |
| `P_TESTE` | Simulação (não grava) |
| `P_VARI` | Variante de layout ALV |
| `P_VBAS` | Visão Básico/MRP/Contab. |
| `P_VCOM` | Visão Compras |
| `P_VVEN` | Visão Vendas |
| `S_BUKRS` | Empresas destino (centros) |
| `S_CBUKR` | Empresas de destino |
| `S_CSPAR` | Setor de atividade destino |
| `S_CVKOR` | Org.vendas de destino |
| `S_CVTWE` | Canal distrib. de destino |
| `S_EKORG` | Org.compras de destino |
| `S_FBUKR` | Empresas de destino |
| `S_KUNNR` | Cliente |
| `S_LIFNR` | Fornecedor |
| `S_MATKL` | Grupo de mercadorias |
| `S_MATNR` | Material |
| `S_MTART` | Tipo de material |
| `S_VKORG` | Org.vendas de destino |
| `S_VTWEG` | Canal distrib. de destino |
| `S_WERKS` | Centros de destino |

Quem é de qual bloco: `P_MAT/P_CLI/P_FOR` = modo · `S_MATNR…S_VTWEG` e
`P_RWERK/P_VBAS/P_VCOM/P_VVEN/P_RVKOR/P_RVTWE` = material · `S_KUNNR`,
`P_RBUKC`, `S_CBUKR`, `P_RVKOC/P_RVTWC/P_RSPRC`, `S_CVKOR/S_CVTWE/S_CSPAR`,
`P_CPARC` = cliente · `S_LIFNR`, `P_RBUKF`, `S_FBUKR`, `P_REKOF`, `S_EKORG` =
fornecedor · `P_TESTE/P_SOBRE/P_VARI` = opções.

Textos repetidos (`P_RBUKC`/`P_RBUKF`, `P_RVKOC`/`P_RVKOR`) são o mesmo
conceito em modos diferentes — só um bloco fica visível por vez.

### 2.1 Valores default da tela

A tela já abre pré-preenchida com o cenário mais usado — todos os campos podem
ser sobrescritos (ou salvos em variante):

| Bloco | Campo | Default |
|---|---|---|
| Modo | Objeto a expandir | **Material** |
| Material | Grupo de mercadorias | `30004` |
| Material | Centro de referência / destinos / empresa | `1000` · `1000` a `1026` · `1000` |
| Material | Visões Básico/MRP/Contab., Compras e Vendas | todas marcadas |
| Material | Área de vendas ref. / destino | `OVBS/10` · `OVBS` canal `01` a `99` |
| Material | Depósito alternat. / Chave prazos alternat. | `DTRA` · `001` (ver seção 5) |
| Cliente | Empresa ref. / destino | `1000` · `1000` |
| Cliente | Área de vendas ref. / destino | `OVBS/10/20` · `OVBS` canal `01` a `99` (setor em branco = todos da TVTA) |
| Cliente | Copiar funções de parceiro | marcado |
| Opções | Simulação | **desmarcada** |
| Opções | Atualizar se já existir | marcada |

Material/cliente/fornecedor **não** têm default — a chave é sempre informada
pelo usuário. O bloco Fornecedor também fica em branco.

⚠️ `Simulação` vem **desmarcada**: a execução padrão da tela **grava**. Para só
conferir o resultado antes, marcar o flag manualmente. O centro de referência
entra no intervalo de destinos (`1000` a `1026`) sem problema — ele é
descartado da lista de destinos pelo próprio programa.

---

## 3. Como usar

### 3.1 Material

1. Informe o(s) material(is) — pode filtrar por tipo e grupo de mercadorias.
2. Informe o **centro de referência** (de onde os dados são copiados).
3. Informe os **centros de destino** e/ou as **empresas de destino** — quando
   você informa uma empresa, o programa expande para **todos os centros dessa
   empresa** (T001W × T001K). O centro de referência nunca entra como destino.
4. Marque as visões:
   - **Básico / MRP / Contabilidade** → cria MARC + MBEW
   - **Compras** → marca a visão de compras na mesma chamada
   - **Vendas** → cria MVKE por org.vendas × canal (independente de centro);
     exige informar a área de vendas de referência e a de destino.
5. Em material novo ou centro novo, vale marcar **Simulação**, conferir o ALV e
   depois desmarcar (o flag vem desmarcado, então sem isso já grava).

Se o material já existir no centro, a linha sai amarela como *"já existe -
nada foi feito"*, a não ser que **Atualizar se já existir** esteja marcado.
Nesse caso o programa reenvia os dados da referência, mas **não sobrepõe o
preço** (preço médio / preço padrão) de um centro que já tem avaliação.

### 3.2 Cliente

1. Informe o(s) cliente(s).
2. Para expandir a empresas: informe a **empresa de referência** e as
   **empresas de destino**.
3. Para expandir a áreas de vendas: informe a **área de vendas de referência**
   completa (org.vendas + canal + setor) e as áreas de destino (o programa faz
   o produto das combinações válidas na TVTA).
4. **Copiar funções de parceiro** copia a KNVP da área de referência (AG/WE/
   RG/RE etc.) para a nova área — sem isso o SAP costuma recusar a criação da
   área de vendas por falta de funções obrigatórias.

Os dois blocos podem ser usados na mesma execução.

### 3.3 Fornecedor

Mesma lógica: empresa de referência → empresas de destino (LFB1) e org. de
compras de referência → org. de compras de destino (LFM1).

---

## 4. O que sai no ALV

Uma linha por **objeto × destino**:

| Coluna | Conteúdo |
|---|---|
| Semáforo | 🟢 expandido · 🔴 erro · 🟡 simulado (passaria) · ℹ️ já existia / nada a fazer |
| Tipo de objeto | Material / Cliente / Fornecedor |
| Código + descrição | Material (sem zeros à esquerda), cliente ou fornecedor |
| Tipo do destino | Centro / Empresa / Área de vendas / Org. compras |
| Destino + descrição | Chave do destino |
| Dados copiados | Visões / segmentos gravados |
| Referência | De onde foi copiado |
| Resultado + mensagem | Mensagem devolvida pela BAPI/API |

A coluna **Resultado** diz exatamente o que aconteceu com cada par
objeto × destino:

| Resultado | Significado |
|---|---|
| `Expandido` | Gravado agora pela BAPI/API |
| `Simulado` | Passou na simulação — gravaria sem erro se rodar valendo |
| `Ja existia` | O objeto já existia naquele destino; nada foi feito (a não ser com *Atualizar se já existir*) |
| `Nada a fazer` | O BAPI aceitou a chamada mas **não mudou nada** — devolveu *"Mat. não pode ser atualizado porque nenh. dados atualizáveis foram informados"*. Acontece com *Atualizar se já existir* quando o objeto já existe no destino e a cópia da referência não traz nenhum valor novo. Sinal azul, não conta como expansão |
| `Erro` | Não foi criado — a mensagem do BAPI/API sai na coluna ao lado |

**Duplo clique** na linha abre o objeto: MM03 (posicionado no centro), XD03 ou
XK03.

O título do ALV traz o placar da execução — `expandidos | erros | s/alterar` — e
avisa em maiúsculas quando foi apenas simulação (aí o contador é *"expandiria"*).
Os rótulos são curtos de propósito: o título do ALV tem 70 caracteres e textos
maiores cortam os contadores. Para separar rapidamente o que deu certo do que não deu,
basta ordenar/filtrar pela coluna **Resultado**.

---

## 5. Como a cópia de campos funciona

- **Cliente e fornecedor**: as APIs `CMD_EI_API` / `VMD_EI_API` usam os
  **mesmos nomes de campo** das tabelas (KNB1, KNVV, LFB1, LFM1), então o
  programa faz `MOVE-CORRESPONDING` da referência e marca automaticamente a
  estrutura de controle `DATAX` para todo campo preenchido (rotina
  `F_MARCA_X`, dinâmica via RTTI). Campos de controle interno são limpos
  (KUNNR/LIFNR, chave da organização, ERDAT, ERNAM, LOEVM, bloqueios).

- **Material**: as estruturas do BAPI (`BAPI_MARC`, `BAPI_MBEW`, `BAPI_MVKE`)
  usam nomes próprios. O de-para fica concentrado na rotina **`F_INIT_MAPS`**
  e é aplicado por `ASSIGN COMPONENT`: **campo que não existir na release é
  simplesmente ignorado, sem dump**. Para incluir um campo novo na cópia basta
  acrescentar uma linha:

```abap
PERFORM f_add_map USING 'CAMPO_TABELA' 'CAMPO_BAPI' CHANGING gt_map_marc.
```

**Diagnóstico e autocorreção do de-para.** Como nome errado não gera erro — o
campo apenas não é copiado —, a rotina `F_CHECK_MAPS` confere o de-para inteiro
contra o dicionário (`MARC`/`MBEW`/`MVKE` × `BAPI_MARC`/`BAPI_MBEW`/`BAPI_MVKE`,
via `DDIF_FIELDINFO_GET`) no início de cada execução de material.

Quando o campo do BAPI não existe com o nome informado, a rotina procura na
estrutura do BAPI um campo com o **mesmo elemento de dados** do campo da tabela
(ex.: `MARC-UEETO` → o campo do BAPI que também usa o elemento `UEETO`); se não
achar, testa o próprio nome do campo da tabela. Candidato único → o de-para é
**corrigido na hora**, naquela execução.

O resultado sai num popup antes do log:

| Coluna | Conteúdo |
|---|---|
| Semáforo | 🟢 corrigido pelo dicionário · 🟡 vários candidatos (escolher) · 🔴 sem equivalente |
| Tabela/Estrutura | `MARC`, `MBEW` ou `MVKE` |
| Campo da tabela · Campo do BAPI | o par como está no `F_INIT_MAPS` |
| Campo usado/sugerido | o que a rotina encontrou no dicionário |
| Situação | o texto do que aconteceu |

O que sair em **verde** convém copiar de volta para o `F_INIT_MAPS` (documenta o
nome certo e economiza a busca em toda execução). O que sair em **vermelho ou
amarelo** precisa de decisão: achar o campo na SE11 da estrutura do BAPI, ou
aceitar que aquele campo não é copiado. Com o de-para todo casado o popup não
aparece mais. Em job de fundo ele não é exibido.

Campos hoje mapeados: ~37 da MARC (grupo de compradores, MRP completo incluindo
**grupo de MRP (DISGR)**, lote/verificação de disponibilidade, centro de lucro,
tolerâncias, lista de fontes, **setor industrial CFOP (INDUS)**), ~13 da MBEW (controle de preço, preço, classe de
avaliação, ledger de material, campos Brasil) e ~17 da MVKE (centro fornecedor,
categoria de item, grupos de material 1-5, **grupo de mat. p/ determinação de
preço (KONDM)**, hierarquia de produto, quantidades mínimas).

Quando a **seleção de campos** (OMS9 / grupo de campos) marca um campo como
obrigatório e ele não é enviado, o BAPI recusa com *"O campo MARC-DISGR/
BAPI_MARC-MRP_GROUP está definido como campo obrigatório"*. A mensagem sempre
traz os dois nomes (tabela e BAPI) — é só acrescentar a linha `f_add_map`
correspondente. Foi o caso de `DISGR` (MRP), `KONDM` (vendas) e `INDUS`
(setor industrial CFOP).

O `HEADDATA-BASIC_VIEW` vai marcado em **todas** as chamadas do BAPI, mesmo
quando só Compras ou só Vendas está selecionado — sem isso o BAPI devolve
*"Operação impossível (p.ex. tipo material errado, centro...)"*. Como o
programa nunca envia `CLIENTDATA`, os dados de nível cliente não são alterados.

### Valor de customizing que não existe no centro de destino

Chave de prazos, planejador de produção, controlador de MRP, depósito, centro de
lucro — tudo isso é customizing **por centro**. O valor do centro de referência
pode simplesmente não existir no destino, e aí o BAPI recusa citando o campo
(*"Valor 000 para campo MARC-FHORI/BAPI_MARC-SM_KEY não permitido"*).

`F_MAT_CENTRO` e `F_MAT_VENDAS` tratam isso repetindo a chamada: identificam o
campo citado na mensagem (`F_CAMPO_ERRO`), limpam esse campo e chamam o BAPI de
novo, até `C_TENT` tentativas (8). Campos-chave (`MATERIAL`, `PLANT`,
`VAL_AREA`…) nunca são descartados, e um campo já descartado não é tentado de
novo — sem risco de laço.

O `F_CAMPO_ERRO` monta candidatos em três frentes, porque nenhuma é confiável
sozinha: (1) o nome depois de `BAPI_…-` no texto da mensagem — a melhor fonte,
já vem o nome do BAPI; (2) o componente `FIELD` da mensagem, que **traz o campo
da tabela** (`MARC-FHORI`) e não o do BAPI; (3) o campo da tabela convertido
pelo próprio de-para (`F_MAP_PARA`). Só é aceito o candidato que existir de fato
na estrutura enviada ao BAPI — candidato que não existe não limparia nada e a
tentativa seguinte cairia no mesmo erro.

O que foi descartado **aparece no início da mensagem do log**: *"(sem SM_KEY)
…"* — no começo porque o texto do BAPI costuma ficar cortado na largura da
coluna. Aparece tanto na linha que deu certo quanto na que continuou com erro,
então dá para distinguir *"o programa não tentou"* de *"tentou e não resolveu"*.

### Valor obrigatório que não existe no centro de destino

Quando o campo é **obrigatório** na seleção de campos, descartar não resolve: o
BAPI recusa por campo vazio. Foi o caso do depósito (`MARC-LGPRO`) e da chave de
prazos (`MARC-FHORI`), ambos cadastro por centro. Para esses dois há parâmetros
de tela com o valor a usar quando o da referência não existe no destino:

| Parâmetro | Campo | Campo do BAPI | Default |
|---|---|---|---|
| `P_LGORT` | Depósito de produção / de suprimento externo | `ISS_ST_LOC`, `SLOC_EXPRC` | `DTRA` |
| `P_FHORI` | Chave de prazos | `SM_KEY` | `001` |

**De onde vêm esses defaults** (levantado em ago/2026, comparando QAS e PRD):

- `DTRA` (*Dep. de Transição*) é o depósito de produção usual dos produtos
  acabados no 1000 e é um dos 18 depósitos que existem em **todos** os centros
  BS02–1026 nos dois sistemas. Os outros candidatos comuns seriam `DEPA`
  (Produto Agrícola) ou `DIND` (Industrialização); os de safra (`DP23`, `MP24`…)
  não servem porque são datados.
- `001` é a **única** chave de prazos cadastrada na T436A para BS03, BS25 e 1026
  — justamente os centros que não têm a `000` do 1000. Os demais centros têm a
  `000` e nem chegam a usar o parâmetro. Atenção: a `001` tem folgas (horizonte
  de abertura 10, margem de segurança 5, antecipação 2, liberação 1), enquanto a
  `000` é sem folgas. Se a uniformidade importar mais, o caminho é criar a `000`
  nesses três centros (SM30 na `V_T436A`) e limpar o parâmetro.

A ordem que o programa segue para cada campo recusado (`F_VALOR_ALT`): usa o
valor alternativo da tela, se houver e se ainda não tiver sido tentado; senão
descarta o campo. Cada alternativa é tentada uma vez só. A mensagem do log marca
as duas coisas: `(alt SM_KEY)` para substituído e `(sem SM_KEY)` para
descartado. Para incluir outro campo nesse tratamento é um `WHEN` novo no
`F_VALOR_ALT` mais o parâmetro de tela.

Para o depósito há ainda uma validação prévia contra a T001L:

`F_AJUSTA_LGORT` roda antes da chamada do BAPI, para `ISS_ST_LOC` (LGPRO) e
`SLOC_EXPRC` (LGFSB): se o depósito copiado da referência existir no centro de
destino, mantém; se não existir, usa o `P_LGORT` (desde que ele exista naquele
centro); se nem esse existir, deixa vazio e o BAPI decide. Com o parâmetro em
branco o comportamento é o de antes.

A alternativa aos parâmetros é criar no centro de destino o depósito / a chave de
prazos da referência — decisão de cadastro, fora do programa. Se o campo é
obrigatório e nem o alternativo serve, a linha fica vermelha com a mensagem do
BAPI: é a informação correta, não bug do programa.

O reconhecimento dessa mensagem (`F_NADA_ATUALIZAR`) é por dois pedaços do texto
(`NENH` + `ATUALIZ` em português, `UPDAT` + ` NO ` em inglês), porque a mensagem
vem no idioma do usuário. Se o código da mensagem for identificado algum dia,
comparar por ele é mais estável.

### Área de avaliação sem ledger de material iniciado

*"Área de avaliação BS20 ainda não está produtiva"* aparece quando os campos de
ledger de material (`MLAST`/`MLMAA` → `ML_SETTLE`/`ML_ACTIVE`) são enviados para
uma área de avaliação onde o ML não foi iniciado (CKMSTART). Essa mensagem **não
cita campo nenhum**, então a extração normal não tem o que descartar — por isso
existe o `F_CAMPO_EXTRA`, que reconhece a mensagem pelo texto e sugere os dois
campos de ML.

Se depois de descartá-los a área ainda recusar a visão contábil, a linha
continua vermelha: aí falta mesmo iniciar o ML no centro (CO/Basis), não é o
programa. Um jeito rápido de saber qual dos dois casos é: `SE16` na `MBEW` com
`BWKEY` do centro — se nenhum material tem registro lá, a área não aceita visão
contábil de jeito nenhum.

O título do ALV traz a **versão do fonte** (`C_VERS`, hoje `v11`) — serve para
confirmar num print qual versão está ativa no sistema, já que copiar o fonte sem
ativar mantém a versão antiga rodando.

A classificação fiscal (MLAN) é enviada junto na criação da visão de vendas —
sem ela o SAP recusa com *"informar classificação fiscal"*.

O par que o BAPI espera é **tipo de imposto + classificação**
(`TAX_TYPE_n` / `TAXCLASS_n`). A MLAN guarda a classificação em
`TAXM1..TAXM9`, mas os tipos (`TATY1..TATY9`) costumam vir vazios do banco —
mandando a classificação sem o tipo o BAPI recusa com *"País BR não prevê tipo
imposto"*. Por isso o programa completa o tipo pelas categorias válidas do país
no customizing da **OVK1**, lidas em ordem de chave — a mesma ordem posicional
das colunas `TAXM1..TAXM9`. Posição sem tipo válido não é enviada.

Como o nome dessa tabela de customizing varia entre releases (`TSTL`, `TSKM`),
a rotina `F_LE_TAX_TYPES` faz a leitura por **SELECT dinâmico**: tenta os
candidatos e usa o primeiro que existir com os campos `ALAND`/`TATYP`. Se
nenhum existir, o programa segue sem a lista (nada de dump) — aí só valem os
tipos que a própria MLAN tiver gravado. Para incluir outro nome de tabela é uma
linha `APPEND` na rotina.

---

## 6. Autorizações verificadas

| Objeto | Quando |
|---|---|
| `M_MATE_WRK` (ACTVT 01 / WERKS) | Expandir material ao centro |
| `F_KNA1_BUK` (ACTVT 01 / BUKRS) | Cliente na empresa |
| `V_KNA1_VKO` (ACTVT 01 / VKORG+VTWEG+SPART) | Cliente na área de vendas |
| `F_LFA1_BUK` (ACTVT 01 / BUKRS) | Fornecedor na empresa |
| `M_LFM1_EKO` (ACTVT 01 / EKORG) | Fornecedor na org. de compras |

Falta de autorização gera linha vermelha no log — não derruba a execução.

Objetos marcados para eliminação (MARA-LVORM, KNA1-LOEVM, LFA1-LOEVM) são
descartados antes do processamento.

---

## 7. Checklist de ativação (o que validar no SAP)

Estes pontos dependem da release instalada e **não dá para conferir fora do
sistema** — verificar na primeira ativação:

1. **`CMD_EI_API` / `VMD_EI_API` existem e a assinatura confere** (SE24 →
   método `MAINTAIN_BAPI`). O programa usa os parâmetros
   `IV_TEST_RUN`, `IV_COLLECT_MESSAGES`, `IS_MASTER_DATA`,
   `ES_MASTER_DATA_CORRECT`, `ES_MESSAGE_CORRECT`,
   `ES_MASTER_DATA_DEFECTIVE`, `ES_MESSAGE_DEFECTIVE`. Se algum nome divergir,
   ajustar as rotinas `F_CLI_CALL` e `F_FOR_CALL`.
2. **Campos obrigatórios pela seleção de campos**: se o log trouxer
   *"O campo &lt;TAB&gt;-&lt;CAMPO&gt;/BAPI_...-&lt;CAMPO&gt; está definido como
   campo obrigatório"*, acrescentar o `f_add_map` do campo citado na mensagem
   (já feito para `DISGR` e `KONDM`). Vale para qualquer campo que a empresa
   torne obrigatório na OMS9.
3. **Classificação fiscal (OVK1)**: conferir em SE16 qual tabela respondeu
   (`TSTL` na maioria das releases) e se a ordem das categorias do país
   corresponde às colunas `TAXM1..TAXM9` da MLAN (é a convenção do SAP). Na
   primeira simulação, comparar a aba
   *Classificação fiscal* na MM03 do material de referência com a do destino —
   se as classificações saírem trocadas entre categorias, revisar a montagem
   de `LT_TAX` em `F_MAT_VENDAS`.
4. **Nomes de campo do de-para do material** (`F_INIT_MAPS`): rodar uma vez em
   simulação e **zerar o popup de diagnóstico** (seção 5) — ele lista de uma vez
   todos os pares que não casam com as estruturas dessa release. Depois
   conferir no ALV/MM03 se os valores esperados vieram. Campo com
   nome errado não dá erro — ele apenas *não é copiado* (foi o que aconteceu
   com `LGPRO`, que no BAPI é `ISS_ST_LOC` e não `PROD_STLOC`). Os mais
   incertos são
   `PUR_STATUS` (MMSTA), `DCHAIN_STATUS` (VMSTA), `INHSEPRODT` (DZEIT) e
   `OWN_PRODUCED` (MBEW-OWNPR). Os campos Brasil da MBEW são `MTUSE`/`MTORG`/
   `OWNPR` (e no BAPI `MAT_USAGE`/`MAT_ORIGIN`/`OWN_PRODUCED`) — os nomes
   `J_1B*` que estavam aqui antes não existem na estrutura.
5. **Nível de avaliação**: o programa assume `MBEW-BWKEY = T001W-BWKEY` do
   centro de destino (avaliação por centro, que é o padrão). Se a empresa
   avaliar por empresa, revisar `F_MAT_CENTRO`.
6. **Cadastrar os textos de seleção** (seção 2) e o título do programa.
7. **Conferir os defaults da tela** (seção 2.1) — centros, empresa e áreas de
   vendas estão fixos no código; se a organização mudar, ajustar os `DEFAULT`.
8. **Teste sugerido**: um material em um centro novo, um cliente em uma
   empresa nova e um fornecedor em uma org. de compras nova — sempre com
   Simulação marcada primeiro, comparando o resultado com uma expansão manual
   por MM01/XD01/XK01.

---

## 8. Limitações conhecidas

- **Só expande, não cria** — o objeto precisa existir (dados gerais) e existir
  na organização de referência.
- **Material**: visões de qualidade (QM), depósito/WM, previsão e programação
  de trabalho não são copiadas (não estavam no escopo). Depósito (MARD) é
  criado pelo próprio movimento de estoque.
- **Cliente/fornecedor**: dados gerais (KNA1/LFA1), classificação fiscal por
  país (KNVI) e parceiros de banco não são tocados — já existem no cliente.
- **Sem carga por planilha**: a entrada é só pela tela de seleção.
- Execução em **diálogo**; para volumes grandes rode em background (a
  simulação também funciona em job).
