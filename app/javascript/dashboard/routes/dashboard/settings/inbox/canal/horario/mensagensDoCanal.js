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

// #3770 — o motivo que a Meta deu para recusar a pergunta, como a tela o mostra: o que trocar no texto. O WhatsApp
// oficial manda um código (PROMOTIONAL…); a Twilio repassa uma frase da Meta, que aparece como veio. Código que a tela
// não conhece fica sem motivo (o texto geral da recusa continua), para nunca mostrar código técnico.
const MOTIVOS_DA_RECUSA = {
  PROMOTIONAL: 'DIVULGACAO',
  INCORRECT_CATEGORY: 'DIVULGACAO',
  TAG_CONTENT_MISMATCH: 'DIVULGACAO',
  ABUSIVE_CONTENT: 'CONTEUDO',
  SCAM: 'CONTEUDO',
  INVALID_FORMAT: 'FORMATO',
};

export const motivoDaRecusa = leitura => {
  const motivo = String(leitura?.rejected_reason || '').trim();
  const chave = MOTIVOS_DA_RECUSA[motivo.toUpperCase()];
  if (chave) return { chave };
  return motivo.includes(' ') ? { palavras: motivo } : null;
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

// Os atalhos do horário (régua nova da #3669): a pessoa escolhe um padrão em 1 toque e o detalhe fica em "Ajustar por
// dia". "24 horas" é o canal sem horário (working_hours_enabled desligado): os dias ficam guardados para quando voltar.
export const ATALHO = {
  COMERCIAL: 'comercial',
  TODOS: 'todos',
  H24: '24h',
  PERSONALIZAR: 'personalizar',
};

const NOVAS_HORAS = { abre: '09:00', fecha: '18:00' };
const mesmasHoras = (a, b) => a.abre === b.abre && a.fecha === b.fecha;
const daSemana = (dias, numero) => dias.find(dia => dia.dia === numero);
const UTEIS = [1, 2, 3, 4, 5];

// Qual atalho descreve o horário gravado. Dias com horas diferentes entre si (ou qualquer outro arranjo) são
// "Personalizar".
export const atalhoDoHorario = (dias, ligado) => {
  if (!ligado) return ATALHO.H24;
  const abertos = dias.filter(dia => dia.ligado);
  if (abertos.length === 7 && abertos.every(dia => dia.diaTodo)) {
    return ATALHO.H24;
  }
  const comHora = abertos.filter(dia => !dia.diaTodo);
  if (!comHora.length || comHora.length !== abertos.length) {
    return ATALHO.PERSONALIZAR;
  }
  const igual = comHora.every(dia => mesmasHoras(dia, comHora[0]));
  if (!igual) return ATALHO.PERSONALIZAR;
  if (abertos.length === 7) return ATALHO.TODOS;
  const soUteis =
    abertos.length === 5 && UTEIS.every(n => daSemana(dias, n)?.ligado);
  return soUteis ? ATALHO.COMERCIAL : ATALHO.PERSONALIZAR;
};

// Os dias de um atalho. Comercial e Todos os dias mantêm as horas que a pessoa já usa (as do primeiro dia aberto com
// hora); sem nenhuma, 9h às 18h.
export const diasDoAtalho = (dias, atalho) => {
  const base = ORDEM.map(n => daSemana(dias, n)).find(
    dia => dia?.ligado && !dia.diaTodo
  );
  const horas = base ? { abre: base.abre, fecha: base.fecha } : NOVAS_HORAS;
  return dias.map(dia => {
    const aberto = atalho === ATALHO.TODOS || UTEIS.includes(dia.dia);
    return { ...dia, ligado: aberto, diaTodo: false, ...horas };
  });
};

// "09:00" → "9h"; "09:30" → "9h30".
export const horaCurta = hora => {
  const [h, m] = String(hora).split(':');
  return `${Number(h)}h${m === '00' ? '' : m}`;
};

// Os dias de segunda a domingo, em sequências de dias seguidos com o mesmo jeito (fechado, o dia todo ou as mesmas
// horas): é o que vira "Seg a Sáb, 9h às 18h · Domingo fechado".
export const gruposDoHorario = dias => {
  const jeito = dia => {
    if (!dia.ligado) return 'fechado';
    return dia.diaTodo ? 'dia-todo' : `${dia.abre}-${dia.fecha}`;
  };
  return ORDEM.map(n => daSemana(dias, n))
    .filter(Boolean)
    .reduce((grupos, dia) => {
      const ultimo = grupos[grupos.length - 1];
      if (ultimo && ultimo.jeito === jeito(dia)) {
        ultimo.dias.push(dia.dia);
      } else {
        grupos.push({ jeito: jeito(dia), dias: [dia.dia], modelo: dia });
      }
      return grupos;
    }, []);
};
