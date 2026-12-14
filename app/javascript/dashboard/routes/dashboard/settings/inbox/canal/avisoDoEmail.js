// #3793 PR 7 — o cartão do topo da caixa de e-mail, com um caminho só por motivo (q1, q2, q8, q9, r1 e as caixas de
// senha). O servidor diz por que a caixa parou (`email_motivo_da_queda`), desde quando a leitura falha de um jeito que
// volta sozinho (`email_instavel_desde`, só depois de 15 minutos) e quando vence a chave da Microsoft da conta
// (`email_chave_vence_em`). Quem não pode mudar lê o mesmo fato e a quem pedir (o cartão junta o "Escrever para").
import { ESTADOS, plataformaDoLogin } from '../canais/estadoDoCanal';

// O aviso de que a chave vence aparece 30 dias antes, como o lembrete do Guia (#3817).
export const DIAS_PARA_AVISAR_A_CHAVE = 30;
// A leitura que falha de um jeito passageiro só vira aviso quando dura 15 minutos: antes disso, volta sem ninguém ver.
export const MINUTOS_PARA_AVISAR_A_INSTABILIDADE = 15;
// Passadas 2 horas, esperar já não é o caminho: o cartão traz o pedido ao suporte (e, na caixa de senha, o endereço).
export const MINUTOS_PARA_PEDIR_AJUDA = 120;

const PROVEDOR_DO_LOGIN = { GMAIL: 'GOOGLE', OUTLOOK: 'MICROSOFT' };

// 'GOOGLE', 'MICROSOFT' ou '' (caixa de senha).
export const provedorDoEmail = caixa =>
  PROVEDOR_DO_LOGIN[plataformaDoLogin(caixa)] || '';

// #3794 — a conta com que se entra de novo: no Google com IMAP, o login da caixa (o mesmo do botão de reautorizar);
// nos outros, o endereço. O servidor diz o mesmo no aviso do Guia (TextoDoAviso#conta_do_login).
export const contaDoLogin = caixa =>
  (provedorDoEmail(caixa) === 'GOOGLE' &&
    caixa.imap_enabled &&
    caixa.imap_login) ||
  caixa.email ||
  '';

// Dias de hoje até o dia (AAAA-MM-DD), no calendário de quem olha. Negativo: já passou.
export const diasAte = (iso, hoje) => {
  const [ano, mes, dia] = String(iso).split('-').map(Number);
  if (!ano || !mes || !dia) return null;
  const alvo = Date.UTC(ano, mes - 1, dia);
  const agora = Date.UTC(hoje.getFullYear(), hoje.getMonth(), hoje.getDate());
  return Math.round((alvo - agora) / 86400000);
};

// O dia e o mês; o ano só quando não é o de hoje (02/01/2027).
const dataCurta = (iso, idioma, hoje) => {
  const [ano, mes, dia] = String(iso).split('-').map(Number);
  return new Intl.DateTimeFormat(idioma, {
    day: '2-digit',
    month: '2-digit',
    ...(ano === hoje.getFullYear() ? {} : { year: 'numeric' }),
  }).format(new Date(ano, mes - 1, dia));
};

const hora = (momento, idioma) =>
  new Intl.DateTimeFormat(idioma, {
    hour: '2-digit',
    minute: '2-digit',
  }).format(momento);

const diaDoMomento = momento =>
  `${momento.getFullYear()}-${momento.getMonth() + 1}-${momento.getDate()}`;

// `t` é o tradutor; `pode` diz se quem olha muda a conexão (integration_manage); `hoje` é um Date; `idioma` é a tag
// BCP 47 de quem olha. Devolve null quando a caixa não tem o que dizer.
export const avisoDoEmail = ({ caixa, pode, hoje, idioma, t }) => {
  const provedor = provedorDoEmail(caixa);
  const base = 'CANAIS_DE_ATENDIMENTO.CANAL.AVISO.EMAIL';
  const doProvedor = chave =>
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    provedor ? t(`${base}.PROVEDOR.${provedor}.${chave}`) : '';
  const valores = {
    email: contaDoLogin(caixa),
    oProvedor: doProvedor('O'),
    OProvedor: doProvedor('O_INICIO'),
    noProvedor: doProvedor('NO'),
    noSite: doProvedor('SITE'),
    comOProvedor: doProvedor('COM'),
  };
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  const tx = (chave, extra = {}) =>
    t(`${base}.${chave}`, { ...valores, ...extra });
  const quemVe = (comPermissao, semPermissao) =>
    pode ? tx(comPermissao) : tx(semPermissao);

  const motivo = caixa.email_motivo_da_queda || '';
  const venceEm = caixa.email_chave_vence_em || '';
  const dias = venceEm ? diasAte(venceEm, hoje) : null;

  // Senha recusada pelo servidor (caixa de senha): a senha nova se salva em "Para quem cuida da tecnologia".
  if (motivo === 'login_recusado') {
    return {
      estado: ESTADOS.EMAIL_PARADO,
      tom: 'vermelho',
      icone: 'i-lucide-lock-keyhole',
      titulo: tx('SENHA.TITULO'),
      texto: quemVe('SENHA.TEXTO', 'SENHA.TEXTO_SEM_PERMISSAO'),
      rotulo: pode ? tx('SENHA.BOTAO') : '',
      semPermissao: !pode,
      aba: 'configuration',
      campo: 'senha',
    };
  }
  // O endereço informado do servidor não é aceito (#3836): o campo do endereço de entrada.
  if (motivo === 'servidor_recusado') {
    return {
      estado: ESTADOS.EMAIL_PARADO,
      tom: 'vermelho',
      icone: 'i-lucide-server-off',
      titulo: tx('SERVIDOR.TITULO'),
      texto: quemVe('SERVIDOR.TEXTO', 'SERVIDOR.TEXTO_SEM_PERMISSAO'),
      rotulo: pode ? tx('SERVIDOR.BOTAO') : '',
      semPermissao: !pode,
      suporte: 'EMAIL_SERVIDOR',
      aba: 'configuration',
      campo: 'servidor',
    };
  }
  // #3715: o servidor de saída recusou a senha. Os e-mails chegam; as respostas não saem. A senha de envio fica logo
  // abaixo da de entrada, em "Para quem cuida da tecnologia".
  if (motivo === 'envio_recusado') {
    return {
      estado: ESTADOS.EMAIL_NAO_SAI,
      tom: 'vermelho',
      icone: 'i-lucide-mail-x',
      titulo: tx('ENVIO.TITULO'),
      texto: quemVe('ENVIO.TEXTO', 'ENVIO.TEXTO_SEM_PERMISSAO'),
      rotulo: pode ? tx('ENVIO.BOTAO') : '',
      semPermissao: !pode,
      suporte: 'EMAIL_ENVIO',
      aba: 'configuration',
      campo: 'senha_de_envio',
    };
  }
  // O provedor recusou a chave da empresa (q9): entrar de novo não resolve, renovar a chave resolve (r1).
  if (motivo === 'chave_recusada' && provedor) {
    const venceu = provedor === 'MICROSOFT' && dias !== null && dias <= 0;
    return {
      estado: ESTADOS.EMAIL_PARADO,
      tom: 'vermelho',
      icone: 'i-lucide-key-round',
      titulo: venceu
        ? tx('CHAVE.VENCEU', { data: dataCurta(venceEm, idioma, hoje) })
        : tx('CHAVE.RECUSADA'),
      texto: quemVe('CHAVE.TEXTO', 'CHAVE.TEXTO_SEM_PERMISSAO'),
      rotulo: pode ? tx('CHAVE.BOTAO') : '',
      semPermissao: !pode,
      acao: 'renovar',
    };
  }
  // O login da caixa perdeu a validade (q2): entrar de novo, com a conta deste e-mail, reconecta esta caixa.
  if (provedor && (motivo || caixa.reauthorization_required)) {
    return {
      estado: ESTADOS.PEDE_LOGIN,
      tom: 'vermelho',
      icone: 'i-lucide-log-in',
      titulo: tx('ENTRAR.TITULO'),
      texto: quemVe('ENTRAR.TEXTO', 'ENTRAR.TEXTO_SEM_PERMISSAO'),
      rotulo: pode ? tx('ENTRAR.BOTAO') : '',
      semPermissao: !pode,
      acao: 'entrar',
    };
  }
  // A leitura falha de um jeito que volta sozinho (q1): âmbar, sem botão. Nada para a pessoa fazer. Passadas 2 horas,
  // o cartão traz o pedido ao suporte e, na caixa de senha, o endereço do servidor (a porta ou o endereço errado
  // também caem aqui).
  const instavelDesde = caixa.email_instavel_desde
    ? new Date(caixa.email_instavel_desde)
    : null;
  const minutos = instavelDesde ? (hoje - instavelDesde) / 60000 : 0;
  if (instavelDesde && minutos >= MINUTOS_PARA_AVISAR_A_INSTABILIDADE) {
    const ontem = new Date(hoje);
    ontem.setDate(ontem.getDate() - 1);
    const valoresDoDesde = {
      hora: hora(instavelDesde, idioma),
      dia: new Intl.DateTimeFormat(idioma, {
        day: '2-digit',
        month: '2-digit',
        ...(instavelDesde.getFullYear() === hoje.getFullYear()
          ? {}
          : { year: 'numeric' }),
      }).format(instavelDesde),
    };
    let desde = tx('INSTAVEL.DESDE_DIA', valoresDoDesde);
    if (diaDoMomento(instavelDesde) === diaDoMomento(hoje))
      desde = tx('INSTAVEL.DESDE_HOJE', valoresDoDesde);
    else if (diaDoMomento(instavelDesde) === diaDoMomento(ontem))
      desde = tx('INSTAVEL.DESDE_ONTEM', valoresDoDesde);
    const titulo = provedor
      ? tx('INSTAVEL.TITULO')
      : tx('INSTAVEL.TITULO_SERVIDOR');
    if (minutos < MINUTOS_PARA_PEDIR_AJUDA)
      return {
        estado: ESTADOS.EMAIL_INSTAVEL,
        tom: 'ambar',
        icone: 'i-lucide-refresh-cw',
        titulo,
        texto: tx('INSTAVEL.TEXTO', { desde }),
      };
    const daSenha = !provedor && pode;
    let chaveDoLongo = 'INSTAVEL.LONGO';
    if (!provedor)
      chaveDoLongo = pode
        ? 'INSTAVEL.LONGO_SERVIDOR'
        : 'INSTAVEL.LONGO_SERVIDOR_SEM_PERMISSAO';
    // O selo deixa de dizer "Reconectando sozinho": o cartão agora pede algo.
    return {
      estado: ESTADOS.EMAIL_DEMORANDO,
      tom: 'ambar',
      icone: 'i-lucide-refresh-cw',
      titulo,
      texto: tx(chaveDoLongo, { desde }),
      // Na caixa de senha, quem só vê fica sabendo a quem pedir o endereço.
      semPermissao: !provedor && !pode,
      suporte: 'EMAIL_INSTAVEL',
      ...(daSenha
        ? {
            rotulo: tx('INSTAVEL.BOTAO_SERVIDOR'),
            aba: 'configuration',
            campo: 'servidor',
          }
        : {}),
    };
  }
  // A chave da Microsoft vence nos próximos 30 dias (q8, q8v).
  if (
    provedor === 'MICROSOFT' &&
    dias !== null &&
    dias <= DIAS_PARA_AVISAR_A_CHAVE
  ) {
    const data = dataCurta(venceEm, idioma, hoje);
    const estimado = Boolean(caixa.email_chave_vence_estimado);
    // Venceu e a caixa ainda não leu de novo: a próxima leitura para. O título já diz que venceu.
    let titulo = tx('VENCE.TITULO', { data });
    if (estimado) titulo = tx('VENCE.TITULO_ESTIMADO', { data });
    else if (dias <= 0) titulo = tx('CHAVE.VENCEU', { data });
    const chaveDoTexto = estimado ? 'VENCE.TEXTO_ESTIMADO' : 'VENCE.TEXTO';
    return {
      estado: ESTADOS.CHAVE_VENCE,
      tom: 'ambar',
      icone: 'i-lucide-calendar-clock',
      titulo,
      texto: tx(pode ? chaveDoTexto : `${chaveDoTexto}_SEM_PERMISSAO`),
      rotulo: pode ? tx('VENCE.BOTAO') : '',
      semPermissao: !pode,
      acao: 'renovar',
    };
  }
  return null;
};
