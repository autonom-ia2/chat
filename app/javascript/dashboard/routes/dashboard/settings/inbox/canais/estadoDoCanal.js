// #3614 — o estado de cada canal na lista "Canais de atendimento", só com o que a listagem de caixas já traz
// (`_inbox.json.jbuilder`): `waha_desconectada`, `waha_desconectada_desde`, `waha_motivo`, `waha_nunca_conectada` e
// `reauthorization_required`.
// Sem chamada nova por canal.
import {
  INBOX_TYPES,
  ehWhatsappDoCelular,
  getInboxIdentifier,
} from 'dashboard/helper/inbox';
import { semDataDeQueda } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';
import {
  nomeEhTelefone,
  soDigitosDoTelefone,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

export const ESTADOS = {
  FUNCIONANDO: 'funcionando',
  CAIU: 'caiu',
  NUNCA_CONECTOU: 'nunca_conectou',
  BLOQUEADO: 'bloqueado',
  EM_CONSERTO: 'em_conserto',
  PEDE_LOGIN: 'pede_login',
  // Só no topo da tela do canal, que lê a conexão ao vivo: o celular conectado é de outro número. A lista não sabe.
  OUTRO_NUMERO: 'outro_numero',
  // Só no topo (#3669): funciona, mas há um aviso (qualidade da Meta, credenciais antigas do Bandwidth).
  COM_ALERTA: 'com_alerta',
  // Só no topo: a Meta deu qualidade baixa ao número. Funciona, e o selo diz que é mais sério que o alerta.
  QUALIDADE_BAIXA: 'qualidade_baixa',
  // Só no topo: a Meta está analisando o nome do número.
  EM_ANALISE: 'em_analise',
  // Só no topo: o chat do site não tem como saber se já está no site (#3687); a tela não afirma que funciona.
  PRONTO_PARA_O_SITE: 'pronto_para_o_site',
  // Só no topo da tela do canal: a saúde da conta (WhatsApp oficial, Twilio) mostra um problema (#3669, A1).
  VER_SAUDE: 'ver_saude',
  // Só no topo: a saúde da conta não abriu agora; não dá para dizer que funciona.
  SAUDE_SEM_RESPOSTA: 'saude_sem_resposta',
  // Só no topo: a saúde da conta ainda não respondeu; o selo não afirma nada (nem verde, nem problema).
  CONFERINDO_SAUDE: 'conferindo_saude',
  // #3793 PR 7: o e-mail parou por um motivo que não é entrar de novo (a chave, a senha, o endereço do servidor).
  EMAIL_PARADO: 'email_parado',
  // #3715: os e-mails chegam, mas as respostas não saem (o servidor de saída recusou a senha).
  EMAIL_NAO_SAI: 'email_nao_sai',
  // Só no topo: a leitura do e-mail falha há 15 minutos de um jeito que volta sozinho (q1).
  EMAIL_INSTAVEL: 'email_instavel',
  // Só no topo: a leitura falha há mais de 2 horas; esperar já não é o caminho, e o cartão traz o que fazer (q1).
  EMAIL_DEMORANDO: 'email_demorando',
  // Só no topo: a chave da Microsoft da conta vence nos próximos 30 dias (q8).
  CHAVE_VENCE: 'chave_vence',
};

export const estadoDoCanal = caixa => {
  if (caixa?.waha_desconectada) {
    if (caixa.waha_motivo === 'banned') return ESTADOS.BLOQUEADO;
    if (caixa.waha_motivo === 'engine_issue') return ESTADOS.EM_CONSERTO;
    return semDataDeQueda(caixa) ? ESTADOS.NUNCA_CONECTOU : ESTADOS.CAIU;
  }
  // Criado e ainda sem o QR lido: a queda só se confirma depois de duas conferências, e até lá ele não está funcionando.
  if (caixa?.waha_nunca_conectada) return ESTADOS.NUNCA_CONECTOU;
  // #3793 PR 7: o e-mail diz por que parou. Só o login que perdeu a validade se resolve entrando de novo; a caixa de
  // senha não traz o `reauthorization_required`, então o motivo é o que a mostra parada.
  const motivoDoEmail = caixa?.email_motivo_da_queda;
  if (motivoDoEmail === 'envio_recusado') return ESTADOS.EMAIL_NAO_SAI;
  if (motivoDoEmail && motivoDoEmail !== 'acesso_revogado')
    return ESTADOS.EMAIL_PARADO;
  if (caixa?.reauthorization_required) return ESTADOS.PEDE_LOGIN;
  return ESTADOS.FUNCIONANDO;
};

// Ordem dos cartões com problema no topo da grade: primeiro o que a pessoa resolve, por último o que é nosso.
const PRIORIDADE = [
  ESTADOS.CAIU,
  ESTADOS.PEDE_LOGIN,
  ESTADOS.EMAIL_PARADO,
  ESTADOS.EMAIL_NAO_SAI,
  ESTADOS.NUNCA_CONECTOU,
  ESTADOS.BLOQUEADO,
  ESTADOS.EM_CONSERTO,
];

export const comProblema = caixas =>
  (caixas || [])
    .map(caixa => ({ caixa, estado: estadoDoCanal(caixa) }))
    .filter(({ estado }) => estado !== ESTADOS.FUNCIONANDO)
    .sort(
      (a, b) => PRIORIDADE.indexOf(a.estado) - PRIORIDADE.indexOf(b.estado)
    );

// O selo do cartão: texto com um ponto colorido. Nunca só cor.
const VERMELHO = { tom: 'bg-n-ruby-3', ponto: 'bg-n-ruby-9' };
const AMBAR = { tom: 'bg-n-amber-3', ponto: 'bg-n-amber-9' };
const AZUL = { tom: 'bg-n-blue-3', ponto: 'bg-n-blue-9' };
export const SELOS = {
  [ESTADOS.FUNCIONANDO]: {
    chave: 'FUNCIONANDO',
    tom: 'bg-n-teal-3',
    ponto: 'bg-n-teal-9',
  },
  [ESTADOS.CAIU]: { chave: 'DESCONECTADO', ...VERMELHO },
  [ESTADOS.PEDE_LOGIN]: { chave: 'PEDE_ENTRAR', ...VERMELHO },
  [ESTADOS.EMAIL_PARADO]: { chave: 'EMAIL_PARADO', ...VERMELHO },
  [ESTADOS.EMAIL_NAO_SAI]: { chave: 'EMAIL_NAO_SAI', ...VERMELHO },
  [ESTADOS.EMAIL_INSTAVEL]: { chave: 'RECONECTANDO', ...AMBAR },
  [ESTADOS.EMAIL_DEMORANDO]: { chave: 'VER_SAUDE', ...AMBAR },
  [ESTADOS.CHAVE_VENCE]: { chave: 'CHAVE_VENCE', ...AMBAR },
  [ESTADOS.NUNCA_CONECTOU]: { chave: 'NAO_CONECTADO', ...VERMELHO },
  [ESTADOS.BLOQUEADO]: { chave: 'BLOQUEADO', ...VERMELHO },
  [ESTADOS.OUTRO_NUMERO]: { chave: 'OUTRO_NUMERO', ...VERMELHO },
  [ESTADOS.EM_CONSERTO]: { chave: 'EM_CONSERTO', ...AMBAR },
  [ESTADOS.COM_ALERTA]: { chave: 'FUNCIONANDO_COM_ALERTA', ...AMBAR },
  [ESTADOS.QUALIDADE_BAIXA]: { chave: 'QUALIDADE_BAIXA', ...AMBAR },
  // Azul: aviso sem nada para a pessoa fazer. Âmbar fica para quando ela precisa agir.
  [ESTADOS.EM_ANALISE]: { chave: 'EM_ANALISE', ...AZUL },
  [ESTADOS.PRONTO_PARA_O_SITE]: { chave: 'PRONTO_PARA_O_SITE', ...AZUL },
  [ESTADOS.VER_SAUDE]: { chave: 'VER_SAUDE', ...AMBAR },
  [ESTADOS.SAUDE_SEM_RESPOSTA]: { chave: 'VER_SAUDE', ...AMBAR },
  [ESTADOS.CONFERINDO_SAUDE]: {
    chave: 'CONFERINDO',
    tom: 'bg-n-slate-3',
    ponto: 'bg-n-slate-9',
  },
};

// O tipo do canal, do jeito que a pessoa fala. Chave em CANAIS_DE_ATENDIMENTO.TIPO.
const TIPO_POR_CANAL = {
  [INBOX_TYPES.WHATSAPP]: 'WHATSAPP_OFICIAL',
  [INBOX_TYPES.INSTAGRAM]: 'INSTAGRAM',
  [INBOX_TYPES.FB]: 'MESSENGER',
  [INBOX_TYPES.EMAIL]: 'EMAIL',
  [INBOX_TYPES.WEB]: 'SITE',
  [INBOX_TYPES.TELEGRAM]: 'TELEGRAM',
  [INBOX_TYPES.LINE]: 'LINE',
  [INBOX_TYPES.SMS]: 'SMS',
  [INBOX_TYPES.TIKTOK]: 'TIKTOK',
  [INBOX_TYPES.TWITTER]: 'X',
  [INBOX_TYPES.API]: 'API',
};

export const tipoDoCanal = caixa => {
  if (ehWhatsappDoCelular(caixa)) return 'WHATSAPP_CELULAR';
  if (caixa?.channel_type === INBOX_TYPES.TWILIO) {
    if (caixa.voice_enabled) return 'LIGACOES';
    return caixa.medium === 'whatsapp' ? 'WHATSAPP' : 'SMS';
  }
  return TIPO_POR_CANAL[caixa?.channel_type] || 'OUTRO';
};

// Onde a pessoa entra de novo quando o canal pede login. Chave em CANAIS_DE_ATENDIMENTO.PLATAFORMA.
export const plataformaDoLogin = caixa => {
  // O Gmail antigo, ligado por IMAP, também entra pelo Google (como no Settings.vue).
  const gmailAntigo = ['imap.gmail.com', 'imap.google.com'].includes(
    caixa?.imap_address
  );
  if (caixa?.provider === 'google' || gmailAntigo) return 'GMAIL';
  if (caixa?.provider === 'microsoft') return 'OUTLOOK';
  const porCanal = {
    [INBOX_TYPES.INSTAGRAM]: 'INSTAGRAM',
    [INBOX_TYPES.FB]: 'FACEBOOK',
    [INBOX_TYPES.TIKTOK]: 'TIKTOK',
    // O WhatsApp oficial do cadastro incorporado reconecta pelo login do Facebook.
    [INBOX_TYPES.WHATSAPP]: 'FACEBOOK',
  };
  return porCanal[caixa?.channel_type] || 'CONTA';
};

// O endereço do canal (número, e-mail, site, @). O token cru do canal API não diz nada a ninguém: fica de fora.
export const enderecoDoCanal = caixa => {
  if (caixa?.channel_type === INBOX_TYPES.API && !ehWhatsappDoCelular(caixa))
    return '';
  const endereco = getInboxIdentifier(caixa) || '';
  // O site sem "https://": é o mesmo endereço, e sobra espaço para o que importa.
  const prefixo = ['https://', 'http://'].find(p => endereco.startsWith(p));
  return prefixo ? endereco.slice(prefixo.length) : endereco;
};

// O celular do Brasil sem o nono dígito (55 + DDD + 8) e com ele são o mesmo número.
const BRASIL = '55';
const TAMANHO_SEM_O_NONO = 12;
const variantesDoNumero = digitos => {
  if (!digitos.startsWith(BRASIL)) return [digitos];
  if (digitos.length === TAMANHO_SEM_O_NONO)
    return [digitos, `${digitos.slice(0, 4)}9${digitos.slice(4)}`];
  if (digitos.length === TAMANHO_SEM_O_NONO + 1)
    return [digitos, `${digitos.slice(0, 4)}${digitos.slice(5)}`];
  return [digitos];
};

// Nome e endereço para a linha. Nome que é só o número do próprio canal aparece uma vez, formatado, e o subtítulo
// fica só com o tipo. O nome digitado aparece como foi escrito (sem mudar maiúsculas).
// #3911: o canal do Instagram nasce com o nome do perfil; quando o nome ainda é ele, aparece como no resto da jornada,
// com @ ("@lojaexemplo"). Nome trocado pela pessoa fica como ela escreveu.
const nomeDoInstagram = (caixa, nome) => {
  const perfil = (caixa?.provider_name || '').trim();
  const semArroba = texto => (texto.startsWith('@') ? texto.slice(1) : texto);
  if (caixa?.channel_type !== INBOX_TYPES.INSTAGRAM || !perfil) return nome;
  return semArroba(nome).toLowerCase() === semArroba(perfil).toLowerCase()
    ? `@${semArroba(perfil)}`
    : nome;
};

export const nomeEEndereco = caixa => {
  const nome = nomeDoInstagram(caixa, (caixa?.name || '').trim());
  const endereco = enderecoDoCanal(caixa);
  const digitosDoEndereco = soDigitosDoTelefone(endereco);
  const nomeEhOEndereco =
    endereco &&
    nomeEhTelefone(nome) &&
    variantesDoNumero(soDigitosDoTelefone(nome)).includes(digitosDoEndereco);
  if (nomeEhOEndereco) return { nome: endereco, endereco: '' };
  return { nome, endereco };
};
