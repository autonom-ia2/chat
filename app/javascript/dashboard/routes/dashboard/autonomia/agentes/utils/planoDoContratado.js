import { idiomaDoPainel } from 'dashboard/components-next/conversa-canal/dataDaConversa';

// #3270 — o preço e os dias grátis do agente contratado, como o servidor manda (Contratados::Gratis.para_tela):
// { dias_gratis, preco_mensal_centavos, moeda, situacao: 'gratis' | 'pausado' | 'liberado', dias_restantes }.
// Nenhum número mora na tela: os dias, o valor e a moeda vêm do servidor, e o valor sai pelo Intl no idioma do painel.
// `dias_restantes` são dias do calendário, no fuso da conta: 0 é o último dia grátis.
export const SITUACAO = {
  GRATIS: 'gratis',
  PAUSADO: 'pausado',
  LIBERADO: 'liberado',
  // #3719 PR 2: a cobrança confirmada, depois dos dias grátis.
  PAGANDO: 'pagando',
};

const CENTAVOS_POR_UNIDADE = 100;
const ICONE_GRATIS = 'i-lucide-gift';
const ICONE_PRECO = 'i-lucide-tag';

// "R$ 197,00" (pt-BR) ou "R$197.00" (en).
export const precoDoPlano = (plano, locale) =>
  new Intl.NumberFormat(idiomaDoPainel(locale), {
    style: 'currency',
    currency: plano.moeda,
  }).format(plano.preco_mensal_centavos / CENTAVOS_POR_UNIDADE);

// A conta que já gastou os dias grátis (pausada, ou pagando) não ganha outros: contratar de novo não os reinicia.
const semGratis = plano =>
  [SITUACAO.PAUSADO, SITUACAO.PAGANDO].includes(plano.situacao);

// A conta já começou os dias grátis: faltam menos que os do modelo. No dia em que contratou faltam todos, e a linha
// de quem nunca contratou ("7 dias grátis, depois…") continua verdadeira.
const comecouOsDiasGratis = plano =>
  plano.situacao === SITUACAO.GRATIS &&
  Number.isInteger(plano.dias_restantes) &&
  plano.dias_restantes < plano.dias_gratis;

// #3947: sem o OK da pessoa nada é cobrado, e a linha diz isso. Quem já deu o OK lê o valor na fatura, sem essa ressalva.
const textoDosDiasGratis = (t, plano, locale) => {
  const preco = precoDoPlano(plano, locale);
  const dias = plano.dias_restantes;
  if (dias === 0) {
    return plano.aceite
      ? t('AGENTS.CONTRATADOS.PLANO.FAIXA_ULTIMO_DIA', { preco })
      : t('AGENTS.CONTRATADOS.PLANO.PRECO_ULTIMO_DIA', { preco });
  }
  return plano.aceite
    ? t('AGENTS.CONTRATADOS.PLANO.FAIXA_GRATIS', { dias, preco }, dias)
    : t('AGENTS.CONTRATADOS.PLANO.PRECO_FALTAM', { dias, preco }, dias);
};

// A linha do cartão e da página do modelo. Quem nunca contratou: "7 dias grátis. Depois, R$ 197,00 por mês, só com o
// seu OK.". Quem já começou os dias grátis: os que faltam ("Faltam 3 dias grátis. Depois…", ou o último dia).
// Quem já usou os dias grátis: "R$ 197,00 por mês. Os dias grátis já foram usados.". Sem plano: nada.
// Conta liberada: sem preço nem dias, nunca "R$ 0,00". Pelo super admin, "Sem cobrança para você"; com o preço 0 da
// instalação (`liberado_por: 'preco_zero'`, que vale só enquanto zerado, #3719), "Sem cobrança por enquanto".
export const linhaDoPreco = (t, plano, locale) => {
  if (!plano) return '';
  if (plano.situacao === SITUACAO.LIBERADO) {
    return plano.liberado_por === 'preco_zero'
      ? t('AGENTS.CONTRATADOS.PLANO.PRECO_POR_ENQUANTO')
      : t('AGENTS.CONTRATADOS.PLANO.PRECO_LIBERADO');
  }
  const preco = precoDoPlano(plano, locale);
  if (semGratis(plano)) {
    return t('AGENTS.CONTRATADOS.PLANO.PRECO_SEM_GRATIS', { preco });
  }
  if (comecouOsDiasGratis(plano)) return textoDosDiasGratis(t, plano, locale);
  const dias = plano.dias_gratis;
  return plano.aceite
    ? t(
        'AGENTS.CONTRATADOS.PLANO.PRECO_COM_GRATIS_ACEITO',
        { dias, preco },
        dias
      )
    : t('AGENTS.CONTRATADOS.PLANO.PRECO_COM_GRATIS', { dias, preco }, dias);
};

// #3947 — o teste grátis na página do modelo: o botão diz "Testar grátis" em vez de "Contratar" quando há dias grátis
// pela frente. null sem eles: pausado ou pagando (já usados), liberado, modelo sem dias grátis ou sem plano; aí o botão
// segue "Contratar", e o valor fica para o fim do teste, com a faixa e o "OK, quero continuar". `comecou`: já faltam
// menos dias que os do modelo, e criar outro agente não os reinicia. `dias`: os que a conta ainda tem (0 = só hoje).
export const testeGratis = plano => {
  if (plano?.situacao !== SITUACAO.GRATIS || !(plano.dias_gratis > 0)) {
    return null;
  }
  const comecou = comecouOsDiasGratis(plano);
  return { comecou, dias: comecou ? plano.dias_restantes : plano.dias_gratis };
};

// #3947 — a linha acima do botão que cria o agente: o que acontece com o dinheiro e com os dias. Vazia para quem já deu
// o OK da cobrança, paga ou está liberado.
export const notaAntesDeCriar = (t, plano) => {
  if (plano?.situacao === SITUACAO.PAUSADO) {
    return t('AGENTS.CONTRATADOS.CONTRATAR.NOTA_PAUSADO');
  }
  const teste = testeGratis(plano);
  if (!teste || plano.aceite) return '';
  const { comecou, dias } = teste;
  if (!comecou) return t('AGENTS.CONTRATADOS.TESTAR.NOTA', { dias }, dias);
  return dias === 0
    ? t('AGENTS.CONTRATADOS.TESTAR.NOTA_ULTIMO_DIA')
    : t('AGENTS.CONTRATADOS.TESTAR.NOTA_JA_COMECOU', { dias }, dias);
};

// O ícone da linha do preço: o presente (o mesmo da faixa) quando há dias grátis; a etiqueta quando é só o preço.
export const iconeDoPreco = plano =>
  plano && !semGratis(plano) ? ICONE_GRATIS : ICONE_PRECO;

// #3719 PR 2 — a faixa da página do agente: nos dias grátis, na pausa e pagando (a linha discreta com "Parar a
// cobrança"). Conta liberada (ou sem plano): sem faixa.
export const mostraFaixa = plano =>
  [SITUACAO.GRATIS, SITUACAO.PAUSADO, SITUACAO.PAGANDO].includes(
    plano?.situacao
  );

const FAIXA = 'AGENTS.CONTRATADOS.PLANO.FAIXA';

// #3912 PR 3 — o plano sem agente (a Prospecção): o texto que fala de quem atende ganha o seu, numa chave irmã com o
// nome do plano (`FAIXA.PROSPECCAO.PAUSADO_TEXTO` por cima de `FAIXA.PAUSADO_TEXTO`). O que ela não troca é o de todos.
// O idioma sem o texto próprio usa o do inglês (o de reserva do painel), não o de todos: o de todos fala de agente e
// de WhatsApp, e estaria errado em qualquer idioma.
const IDIOMA_DE_RESERVA = 'en';
export const comProprio = (t, te, proprio) => {
  if (!proprio || !te) return t;
  return (chave, ...resto) => {
    const ponto = chave.lastIndexOf('.');
    const dele = `${chave.slice(0, ponto)}.${proprio}.${chave.slice(ponto + 1)}`;
    return te(dele) || te(dele, IDIOMA_DE_RESERVA)
      ? t(dele, ...resto)
      : t(chave, ...resto);
  };
};

// "19/12" (pt-BR) ou "Dec 19" (en). Data ISO do servidor ("2026-12-19": o dia do calendário no fuso da conta) sai
// como veio; um momento ("2026-12-12T01:30:00Z": quando alguém tocou) sai no dia de quem lê, não no do UTC.
export const diaDoPlano = (iso, locale) => {
  if (!iso) return '';
  const idioma = idiomaDoPainel(locale);
  const soODia = iso.length === 10;
  const opcoes = idioma.startsWith('pt')
    ? { day: '2-digit', month: '2-digit' }
    : { day: 'numeric', month: 'short' };
  if (soODia) opcoes.timeZone = 'UTC';
  return new Intl.DateTimeFormat(idioma, opcoes).format(
    new Date(soODia ? `${iso}T12:00:00Z` : iso)
  );
};

// O dia seguinte a uma data ISO, também em ISO.
const diaSeguinte = iso => {
  const dia = new Date(`${iso}T12:00:00Z`);
  dia.setUTCDate(dia.getUTCDate() + 1);
  return dia.toISOString().slice(0, 10);
};

// "Ana ou Bruno" no idioma do painel: qualquer um deles resolve.
export const nomesEmLista = (nomes, locale) =>
  new Intl.ListFormat(idiomaDoPainel(locale), {
    style: 'long',
    type: 'disjunction',
  }).format(nomes);

// Qual faixa: o que a pessoa lê e o que pode fazer. `acao`: 'aceitar' (o "OK, quero continuar", ou o "Continuar com
// {nome}" depois de parar), 'parar' ou null.
// `voltou`: a pessoa acabou de tocar em OK na pausa, e a página mostra uma vez que o agente voltou a atender.
// `espera` (#3807, só na Cotação): o OK foi dado, os dias grátis acabaram e o Aggilizador não aceita a senha da
// corretora. Nada é cobrado até o agente voltar a cotar: uma linha discreta, como a de quem paga, com "Parar a
// cobrança". O passo da senha é o do topo da página, que já mostra o problema da conexão.
const tipoDaFaixa = (plano, voltou) => {
  if (plano.situacao === SITUACAO.PAUSADO) return 'pausado';
  if (voltou && plano.aceite) return 'voltou';
  if (plano.parada) return 'parou';
  if (plano.situacao === SITUACAO.PAGANDO) {
    return plano.aceite?.espera_conexao ? 'espera' : 'pagando';
  }
  if (plano.aceite) return 'aceito';
  if (plano.dias_restantes === 0) return 'ultimo_dia';
  // #3719: o plano acabou de sair do preço 0. A faixa diz por que a cobrança começou ("Bia agora tem preço").
  return plano.saiu_do_zero ? 'saiu' : 'gratis';
};

const COR = {
  gratis: 'blue',
  saiu: 'blue',
  ultimo_dia: 'amber',
  aceito: 'teal',
  voltou: 'teal',
  parou: 'amber',
  pausado: 'amber',
  pagando: 'slate',
  espera: 'slate',
};

const ICONE = {
  gratis: ICONE_GRATIS,
  saiu: ICONE_GRATIS,
  ultimo_dia: ICONE_GRATIS,
  aceito: 'i-lucide-circle-check',
  voltou: 'i-lucide-circle-check',
  parou: 'i-lucide-circle-pause',
  pausado: 'i-lucide-circle-pause',
  pagando: ICONE_PRECO,
  espera: ICONE_PRECO,
};

const ACAO = {
  gratis: 'aceitar',
  saiu: 'aceitar',
  ultimo_dia: 'aceitar',
  aceito: 'parar',
  voltou: 'parar',
  parou: 'aceitar',
  pausado: 'aceitar',
  pagando: 'parar',
  espera: 'parar',
};

const titulos = (t, tipo, valores, plano) =>
  ({
    gratis: t(`${FAIXA}.GRATIS_TITULO`, valores, plano.dias_restantes),
    saiu: t(`${FAIXA}.SAIU_TITULO`, valores, plano.dias_restantes),
    ultimo_dia: t(
      plano.saiu_do_zero
        ? `${FAIXA}.SAIU_ULTIMO_TITULO`
        : `${FAIXA}.ULTIMO_TITULO`,
      valores
    ),
    aceito: t(`${FAIXA}.ACEITO_TITULO`, valores),
    voltou: t(`${FAIXA}.VOLTOU_TITULO`, valores),
    parou: t(`${FAIXA}.PAROU_TITULO`, valores),
    pausado: t(
      plano.parada
        ? `${FAIXA}.PAUSADO_TITULO_PAROU`
        : `${FAIXA}.PAUSADO_TITULO_GRATIS`,
      valores
    ),
    pagando: '',
    espera: '',
  })[tipo];

// Quem não administra não tem o botão: o texto diz quem toca, em vez de mandar tocar.
// #3719: a faixa `saiu` diz o motivo só no título; o texto é o mesmo dos dias grátis.
const textos = (t, situacao, valores, plano, admin) => {
  const tipo = situacao === 'saiu' ? 'gratis' : situacao;
  // #3807: com a senha do Aggilizador recusada, o preço dos dias grátis vem com a condição (só cobra quando voltar a cotar).
  const espera =
    plano.senha_recusada && ['gratis', 'ultimo_dia'].includes(tipo)
      ? '_ESPERA'
      : '';
  if (!admin && ACAO[tipo] === 'aceitar') {
    return t(`${FAIXA}.${tipo.toUpperCase()}_TEXTO_SO_VE${espera}`, valores);
  }
  if (espera) return t(`${FAIXA}.${tipo.toUpperCase()}_TEXTO_ESPERA`, valores);
  // #3807: com o OK e a senha do Aggilizador recusada, não há data de cobrança para mostrar.
  if (plano.aceite?.espera_conexao && ['aceito', 'voltou'].includes(tipo)) {
    return t(`${FAIXA}.${tipo.toUpperCase()}_TEXTO_ESPERA`, valores);
  }
  if (tipo === 'parou') {
    const gratis = plano.situacao === SITUACAO.GRATIS;
    return t(
      gratis ? `${FAIXA}.PAROU_TEXTO_GRATIS` : `${FAIXA}.PAROU_TEXTO_PAGO`,
      valores
    );
  }
  return t(`${FAIXA}.${tipo.toUpperCase()}_TEXTO`, valores);
};

// O recado pronto para quem não administra mandar a quem administra (só quando há o que pedir).
const recadoDe = (t, tipo, valores, plano) => {
  if (ACAO[tipo] !== 'aceitar') return '';
  const chave = {
    gratis: 'RECADO_GRATIS',
    saiu: 'RECADO_SAIU',
    ultimo_dia: plano.saiu_do_zero ? 'RECADO_SAIU' : 'RECADO_ULTIMO',
    parou: 'RECADO_PAROU',
    pausado: plano.senha_recusada ? 'RECADO_PAUSADO_ESPERA' : 'RECADO_PAUSADO',
  }[tipo];
  return t(`${FAIXA}.${chave}`, valores, plano.dias_restantes ?? 0);
};

// O cartão da pausa no topo da Cotação (#3719 PR 3c). `senha_recusada` (#3807): o OK não cobra até o agente voltar a
// cotar, e o cartão diz isso antes do toque, junto do preço. Para quem administra, os dois passos ficam juntos no
// cartão, numerados: o OK (volta a atender) e a senha nova (volta a cotar), cada um com o seu botão.
// Na aba Conexão (`naConexao`), o passo 2 fica sem o botão que traria a pessoa para onde ela já está; com o campo da
// senha logo abaixo do cartão (`senhaAbaixo`), o texto aponta para ele.
const cartaoDaPausa = (
  t,
  valores,
  plano,
  admin,
  { comPassos, senhaAbaixo, naConexao }
) => {
  const espera = plano.senha_recusada ? '_ESPERA' : '';
  const passos = comPassos && admin && plano.senha_recusada;
  const semBotao = naConexao || senhaAbaixo;
  return {
    passos: passos
      ? {
          ok: t(`${FAIXA}.COTACAO_PASSO_OK`, valores),
          senha: t(
            `${FAIXA}.COTACAO_PASSO_SENHA${senhaAbaixo ? '_ABAIXO' : ''}`,
            valores
          ),
          botaoSenha: semBotao ? '' : t(`${FAIXA}.COTACAO_BOTAO_SENHA`),
          notaSenha: semBotao ? '' : t(`${FAIXA}.COTACAO_NOTA_SENHA`),
        }
      : null,
    titulo: t(
      plano.parada
        ? `${FAIXA}.COTACAO_PAUSADO_PAROU`
        : `${FAIXA}.COTACAO_PAUSADO_GRATIS`
    ),
    texto: t(
      admin
        ? `${FAIXA}.COTACAO_PAUSADO_TEXTO${passos ? '_PASSOS' : espera}`
        : `${FAIXA}.COTACAO_PAUSADO_TEXTO_SO_VE${espera}`,
      valores
    ),
    preco: t(`${FAIXA}.COTACAO_PAUSADO_PRECO${espera}`, valores),
  };
};

// #3807: o último dia grátis com a senha do Aggilizador recusada. Sem o OK, o agente pausa à meia-noite mesmo com a
// senha nova: o OK é o único botão cheio da página, e o passo da senha (o destaque do topo) fica em contorno.
export const okAntesDaSenha = plano =>
  Boolean(plano?.senha_recusada) &&
  mostraFaixa(plano) &&
  tipoDaFaixa(plano, false) === 'ultimo_dia';

// A faixa do plano, pronta para a tela, ou null (`mostraFaixa` falso). O estado, as datas e o preço vêm do servidor
// (`Contratados::Gratis.para_tela`). A pausa e o último dia são alerta (`role="alert"`); o resto, aviso (`status`).
// `admin`: quem administra a conta toca no botão; quem não administra lê quem resolve e o recado (decisão 6).
// `naCotacao` (#3719 PR 3c): o botão do Agente de Cotação fica na página Cotação, e o recado manda para lá.
// O dia de hoje no relógio de quem olha, no formato das datas do plano (`2027-01-18`).
const hojeNaData = () => {
  const d = new Date();
  const doisDigitos = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${doisDigitos(d.getMonth() + 1)}-${doisDigitos(d.getDate())}`;
};

export const faixaDoPlano = (
  tDeTodos,
  plano,
  locale,
  {
    nome = '',
    admin = false,
    quemResolve = [],
    voltou = false,
    naCotacao = false,
    // #3807: o cartão da pausa com os dois passos numerados (a tela nova da Cotação, que tem o campo da senha).
    comPassos = false,
    // #3807: o cartão da pausa está na aba Conexão, com o campo da senha nova logo abaixo.
    senhaAbaixo = false,
    // #3807: o cartão da pausa está na aba Conexão (o passo 2 sem botão).
    naConexao = false,
    // #3912 PR 3: os textos próprios do plano sem agente (`comProprio`).
    te = null,
    proprio = '',
  } = {}
) => {
  if (!mostraFaixa(plano)) return null;
  const t = comProprio(tDeTodos, te, proprio);
  const tipo = tipoDaFaixa(plano, voltou);
  const ate = plano.parada?.atende_ate;
  const valores = {
    nome,
    dias: plano.dias_restantes,
    preco: precoDoPlano(plano, locale),
    fim: diaDoPlano(plano.ultimo_dia_gratis, locale),
    cobra: diaDoPlano(
      plano.aceite?.cobra_desde || (ate && diaSeguinte(ate)),
      locale
    ),
    ate: diaDoPlano(ate, locale),
    em: diaDoPlano(plano.parada?.em, locale),
    por: plano.parada?.por || t(`${FAIXA}.POR_SEM_NOME`),
    quem: nomesEmLista(quemResolve, locale),
    onde: t(`${FAIXA}.${naCotacao ? 'ONDE_COTACAO' : 'ONDE_AGENTE'}`, { nome }),
  };
  const acao = ACAO[tipo];
  const rotuloAcao = {
    aceitar:
      tipo === 'parou'
        ? t(`${FAIXA}.CONTINUAR`, valores)
        : t(`${FAIXA}.OK`, valores),
    parar: t(`${FAIXA}.PARAR`),
  }[acao];
  // Na Cotação, a pausa é o cartão do topo: o título diz o motivo, e o preço vai embaixo do botão.
  const cartao = naCotacao && tipo === 'pausado';
  return {
    situacao: tipo,
    cartao,
    cor: COR[tipo],
    papel: ['pausado', 'ultimo_dia'].includes(tipo) ? 'alert' : 'status',
    icone: ICONE[tipo],
    titulo: titulos(t, tipo, valores, plano),
    texto:
      !admin && tipo === 'aceito'
        ? t(
            quemResolve.length
              ? `${FAIXA}.ACEITO_TEXTO_SO_VE`
              : `${FAIXA}.ACEITO_TEXTO_SO_VE_SEM_NOME`,
            valores
          )
        : textos(t, tipo, valores, plano, admin),
    ...(cartao &&
      cartaoDaPausa(t, valores, plano, admin, {
        comPassos,
        senhaAbaixo,
        naConexao,
      })),
    acao: admin ? acao : null,
    rotuloAcao: admin ? rotuloAcao : '',
    // #3807: com a senha recusada, o OK cede o destaque ao passo da senha, menos no último dia grátis: sem o OK, o
    // agente pausa à meia-noite mesmo com a senha nova.
    // #3912 PR 3: no plano sem agente (a Prospecção), enquanto as buscas ainda funcionam (dias grátis longe do fim, ou a
    // cobrança parada antes do último dia de atendimento), o botão de pagar não fica cheio acima do trabalho da página: o
    // OK cheio é do último dia e da pausa (diretor de arte).
    okEmContorno:
      (Boolean(plano.senha_recusada) && tipo !== 'ultimo_dia') ||
      (Boolean(proprio) &&
        (['gratis', 'saiu'].includes(tipo) ||
          (tipo === 'parou' && Boolean(ate) && ate > hojeNaData()))),
    // #3807: esperando voltar a cotar, nada é cobrado: "Parar a cobrança" é um link discreto, não um botão do mesmo
    // peso do OK (a linha discreta da espera já faz assim).
    pararDiscreto: acao === 'parar' && Boolean(plano.aceite?.espera_conexao),
    // #3912 PR 3: "Parar a cobrança" da Prospecção, no celular, na largura do texto: ação rara, sem o peso da principal.
    pararCurto: Boolean(proprio),
    discreta: ['pagando', 'espera'].includes(tipo),
    pedido:
      !admin && acao === 'aceitar'
        ? t(
            quemResolve.length ? `${FAIXA}.SO_VE` : `${FAIXA}.SO_VE_SEM_NOME`,
            valores,
            quemResolve.length
          )
        : '',
    recado: admin ? '' : recadoDe(t, tipo, valores, plano),
  };
};
