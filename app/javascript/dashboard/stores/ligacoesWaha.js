// As ligações de voz da caixa WAHA que este painel está mostrando (#3502). Cada uma vira um CartaoDaLigacao, e o
// estado dela segue o do cartão (components-next/call/waha/estados.js). Fica de fora do store `calls` (Meta e
// Twilio): aqui o cartão continua depois do fim ("Ligação encerrada", "A ligação caiu") até a pessoa fechar.
import { defineStore } from 'pinia';
import {
  ESTADOS,
  AINDA_TOCANDO,
  CHAMANDO_O_CLIENTE,
} from 'dashboard/components-next/call/waha/estados';

// O `provider` dos avisos voice_call.* das ligações da caixa WAHA.
export const PROVEDOR_WAHA = 'waha';

// Em curso com este atendente (uma por atendente). Chamando o cliente (#3509) também conta.
export const EM_CURSO = [
  ESTADOS.ABRINDO_MICROFONE,
  ESTADOS.EM_LIGACAO,
  ESTADOS.RECONECTANDO,
  ...CHAMANDO_O_CLIENTE,
];

const RECUSADA = ['agent_rejected', 'rejected_here', 'rejected_elsewhere'];
const CAIU = ['agent_disconnected', 'session_stopped'];

export const daLigacao = data => ({
  id: data.id,
  callId: data.call_id,
  conversationId: data.conversation_id,
  conversationDisplayId: data.conversation_display_id,
  inboxId: data.inbox_id,
  caixa: data.inbox_name || '',
  contato: {
    nome: data.caller?.name || data.caller?.phone || '',
    telefone: data.caller?.phone || '',
    avatar: data.caller?.avatar || '',
  },
  estado: ESTADOS.TOCANDO,
  // Quando o toque chegou aqui (ms), para o limite do toque.
  chegouEm: Date.now(),
  // Quando a conversa começou (ms), para o relógio do cartão.
  inicio: null,
  duracaoFinal: null,
  // O áudio fechou com "terminou" antes de o servidor dizer como: o aviso do servidor ainda pode corrigir.
  fimProvisorio: false,
  colega: '',
  pequeno: false,
  silenciado: false,
  foneTrocado: false,
  progresso: 0,
  // #3530: a agente de IA que atende se ninguém atender (o nome) e quando (ms); e se quem atendeu foi ela.
  agente: '',
  agenteAte: null,
  agenteIa: false,
});

// Ligação feita (#3509): o motivo do motor de o cliente não ter falado. Cancelada aqui some.
const SEM_RESPOSTA_DO_CLIENTE = {
  busy: ESTADOS.OCUPADO,
  rejected_remote: ESTADOS.RECUSADA,
  ringing_timeout: ESTADOS.NAO_ATENDEU,
  unreachable: ESTADOS.NAO_CHEGOU,
};
const CANCELADA = ['cancelled_here', 'agent_hangup'];

// O cartão no fim da ligação, pelo motivo que o motor (ou o painel) deu. null = some (recusada).
export const estadoDoFim = (ligacao, data) => {
  const motivo = data.end_reason;
  // Na ligação feita (#3509), duração no fim também é conversa: o aviso de que o cliente atendeu pode ter se perdido.
  const conversaram =
    ligacao.fimProvisorio ||
    [ESTADOS.EM_LIGACAO, ESTADOS.RECONECTANDO].includes(ligacao.estado) ||
    Boolean(ligacao.saida && data.duration_seconds > 0);
  if (conversaram) {
    if (motivo === 'media_failed') return ESTADOS.SEM_SOM;
    if (CAIU.includes(motivo)) return ESTADOS.CAIU;
    return ESTADOS.ENCERRADA;
  }
  if (ligacao.saida) {
    if (CANCELADA.includes(motivo)) return null;
    // O áudio deste navegador não subiu enquanto chamava: o cliente não ficou sem resposta, a ligação caiu.
    if (CAIU.includes(motivo) || motivo === 'media_failed') return ESTADOS.CAIU;
    return SEM_RESPOSTA_DO_CLIENTE[motivo] || ESTADOS.NAO_ATENDEU;
  }
  if (motivo === 'accepted_elsewhere') return ESTADOS.NO_CELULAR;
  if (RECUSADA.includes(motivo)) return null;
  return ESTADOS.PERDIDA;
};

// Só muda o cartão que ainda esperava o fim: os já encerrados ficam como estão.
const ESPERA_O_FIM = [...AINDA_TOCANDO, ...EM_CURSO];

export const useLigacoesWahaStore = defineStore('ligacoesWaha', {
  // `falas`: o que é dito nas ligações que a agente de IA atendeu (#3530), por `call_id` do motor, para a linha da
  // ligação na conversa mostrar ao vivo. Some no fim da ligação: o registro completo fica na ligação.
  state: () => ({ ligacoes: [], falas: {} }),

  getters: {
    emCurso: state => state.ligacoes.find(l => EM_CURSO.includes(l.estado)),
  },

  actions: {
    tocou(data) {
      if (this.ligacoes.some(l => l.id === data.id)) return;
      this.ligacoes.unshift(daLigacao(data));
    },

    // A ligação em curso de quem recarregou a página: volta reconectando. A feita pelo atendente (#3509) volta
    // como feita, com as ações e as mensagens prontas dela.
    retomar(data) {
      this.remover(data.id);
      this.ligacoes.unshift({
        ...daLigacao(data),
        ...(data.direction === 'outbound' && { saida: {} }),
        estado: ESTADOS.RECONECTANDO,
        inicio: data.started_at ? data.started_at * 1000 : Date.now(),
      });
    },

    // A ligação feita por este atendente (#3509): o cartão aparece já, antes do microfone e do motor. O id
    // provisório troca pelo do registro quando o servidor responde (`registrada`).
    pedirLigacao({ ref, conversationDisplayId, inboxId, caixa, contato }) {
      if (this.emCurso) return null;
      const ligacao = {
        ...daLigacao({}),
        id: `saida-${ref}`,
        ref,
        saida: {},
        conversationDisplayId,
        inboxId,
        caixa: caixa || '',
        contato: { nome: '', telefone: '', avatar: '', ...contato },
        estado: ESTADOS.ABRINDO_MICROFONE,
      };
      this.ligacoes.unshift(ligacao);
      return ligacao.id;
    },

    registrada(idProvisorio, data) {
      const ligacao = this.ligacoes.find(l => l.id === idProvisorio);
      if (!ligacao) return;
      Object.assign(ligacao, {
        id: data.id,
        callId: data.call_id,
        conversationId: data.conversation_id,
        estado: ESTADOS.CHAMANDO,
      });
    },

    // Alguém atendeu pelo painel. Se foi outra pessoa, o cartão que ainda toca aqui diz quem.
    atendida(data, eu) {
      const ligacao = this.ligacoes.find(l => l.id === data.id);
      // O cliente atendeu a ligação feita daqui (#3509).
      if (ligacao?.saida) {
        if (CHAMANDO_O_CLIENTE.includes(ligacao.estado))
          Object.assign(ligacao, {
            estado: ESTADOS.EM_LIGACAO,
            inicio: data.started_at ? data.started_at * 1000 : Date.now(),
          });
        return;
      }
      if (!ligacao || EM_CURSO.includes(ligacao.estado)) return;
      if (data.accepted_by_agent_id === eu) {
        // Atendeu em outra aba: esta só sai do caminho.
        this.remover(data.id);
        return;
      }
      Object.assign(ligacao, {
        estado: ESTADOS.POR_COLEGA,
        colega: data.accepted_by_agent_name || '',
        agenteIa: data.agente_ia === true,
        agenteAte: null,
      });
    },

    // A agente de IA vai atender esta ligação daqui a `segundos`, se ninguém da equipe atender antes.
    agenteVaiAtender(data) {
      const ligacao = this.ligacoes.find(l => l.id === data.id);
      if (!ligacao || !AINDA_TOCANDO.includes(ligacao.estado)) return;
      Object.assign(ligacao, {
        agente: data.agente || '',
        agenteAte: Date.now() + (data.segundos || 0) * 1000,
      });
    },

    fala(data) {
      if (!data.call_id || !data.texto) return;
      // As últimas 50 bastam para acompanhar; a conversa inteira fica no registro da ligação.
      if (!this.falas[data.call_id]) this.falas[data.call_id] = [];
      const falas = this.falas[data.call_id];
      falas.push({ lado: data.lado, texto: data.texto, t: data.t });
      if (falas.length > 50) falas.splice(0, falas.length - 50);
    },

    terminou(data) {
      if (this.falas[data.call_id]) {
        const { [data.call_id]: _fim, ...resto } = this.falas;
        this.falas = resto;
      }
      const ligacao = this.ligacoes.find(l => l.id === data.id);
      if (!ligacao) return;
      if (!ESPERA_O_FIM.includes(ligacao.estado) && !ligacao.fimProvisorio)
        return;
      const estado = estadoDoFim(ligacao, data);
      if (!estado) {
        this.remover(data.id);
        return;
      }
      const duracao =
        data.duration_seconds ??
        (ligacao.inicio
          ? Math.round((Date.now() - ligacao.inicio) / 1000)
          : null);
      Object.assign(ligacao, {
        estado,
        fimProvisorio: false,
        duracaoFinal:
          ligacao.inicio || data.duration_seconds > 0 ? duracao : null,
        pequeno: false,
      });
    },

    mudar(id, mudancas) {
      const ligacao = this.ligacoes.find(l => l.id === id);
      if (ligacao) Object.assign(ligacao, mudancas);
    },

    remover(id) {
      this.ligacoes = this.ligacoes.filter(l => l.id !== id);
    },
  },
});
