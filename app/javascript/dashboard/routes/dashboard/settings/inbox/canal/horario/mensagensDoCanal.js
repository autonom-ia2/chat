// #3669 — regras da parte "Horário e mensagens" do canal conectado, sem tela: como cada canal mostra a pesquisa de
// satisfação ao cliente e o que a frase do agente de IA diz sobre o horário.
import { INBOX_TYPES } from 'dashboard/helper/inbox';

// Como o cliente responde a pesquisa: no chat do site, com as carinhas ou estrelas na própria conversa; no WhatsApp
// oficial e no WhatsApp da Twilio, por um modelo aprovado pela Meta, com um botão; nos outros canais, por um link.
export const JEITO_DA_PESQUISA = {
  SITE: 'site',
  MODELO: 'modelo',
  LINK: 'link',
};

export const jeitoDaPesquisa = caixa => {
  const tipo = caixa?.channel_type;
  if (tipo === INBOX_TYPES.WEB) return JEITO_DA_PESQUISA.SITE;
  if (tipo === INBOX_TYPES.WHATSAPP) return JEITO_DA_PESQUISA.MODELO;
  if (tipo === INBOX_TYPES.TWILIO && caixa?.medium === 'whatsapp') {
    return JEITO_DA_PESQUISA.MODELO;
  }
  return JEITO_DA_PESQUISA.LINK;
};

// O "Quando atende" do agente de IA que atende primeiro (response_window). Sem agente da plataforma, null.
export const FRASE_DO_AGENTE = {
  always: 'SEMPRE',
  business_hours: 'NO_HORARIO',
  outside_business_hours: 'FORA_DO_HORARIO',
};

export const fraseDoAgente = quando => FRASE_DO_AGENTE[quando] || null;

// A situação do modelo da pesquisa na Meta, a partir da leitura de status (inboxes/getCSATTemplateStatus).
export const SITUACAO_DO_MODELO = {
  APROVADO: 'APROVADO',
  EM_ANALISE: 'EM_ANALISE',
  RECUSADO: 'RECUSADO',
  SEM_MODELO: 'SEM_MODELO',
};

export const situacaoDoModelo = leitura => {
  if (!leitura?.template_exists) return SITUACAO_DO_MODELO.SEM_MODELO;
  const status = String(leitura.status || '').toUpperCase();
  if (status === 'APPROVED') return SITUACAO_DO_MODELO.APROVADO;
  if (status === 'REJECTED') return SITUACAO_DO_MODELO.RECUSADO;
  return SITUACAO_DO_MODELO.EM_ANALISE;
};

// O dia que vale de modelo para "usar este horário nos outros dias": o primeiro dia aberto da semana, de segunda a
// domingo (o horário comercial começa na segunda).
const ORDEM = [1, 2, 3, 4, 5, 6, 0];
export const diaModelo = dias =>
  ORDEM.map(numero => dias.find(dia => dia.dia === numero)).find(
    dia => dia?.ligado
  ) || null;

// Os outros dias abertos que ainda não têm o horário do dia modelo.
export const diasParaCopiar = dias => {
  const modelo = diaModelo(dias);
  if (!modelo) return [];
  return dias.filter(
    dia =>
      dia.ligado &&
      dia.dia !== modelo.dia &&
      (dia.diaTodo !== modelo.diaTodo ||
        (!modelo.diaTodo &&
          (dia.abre !== modelo.abre || dia.fecha !== modelo.fecha)))
  );
};

export const copiarHorario = dias => {
  const modelo = diaModelo(dias);
  if (!modelo) return dias;
  return dias.map(dia =>
    dia.ligado
      ? {
          ...dia,
          diaTodo: modelo.diaTodo,
          abre: modelo.abre,
          fecha: modelo.fecha,
        }
      : dia
  );
};
