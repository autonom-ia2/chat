// As ligações de voz da caixa WAHA que este painel está mostrando (#3502). Cada uma vira um CartaoDaLigacao, e o
// estado dela segue o do cartão (components-next/call/waha/estados.js). Fica de fora do store `calls` (Meta e
// Twilio): aqui o cartão continua depois do fim ("Ligação encerrada", "A ligação caiu") até a pessoa fechar.
import { defineStore } from 'pinia';
import {
  ESTADOS,
  AINDA_TOCANDO,
  CLIENTE_NA_MUSICA,
  CHAMANDO_O_CLIENTE,
} from 'dashboard/components-next/call/waha/estados';

// O `provider` dos avisos voice_call.* das ligações da caixa WAHA.
export const PROVEDOR_WAHA = 'waha';

// Em curso com este atendente (uma por atendente). Com o cliente na música (#3512), a ligação continua com ele;
// chamando o cliente (#3509) também conta.
export const EM_CURSO = [
  ESTADOS.ABRINDO_MICROFONE,
  ESTADOS.EM_LIGACAO,
  ESTADOS.RECONECTANDO,
  ...CLIENTE_NA_MUSICA,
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
  // Quem abriu a página com a ligação já tocando (#3530) recebe há quantos segundos ela toca: o limite conta dali,
  // sem depender do relógio do computador bater com o do servidor.
  chegouEm: Date.now() - (data.tocando_ha || 0) * 1000,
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
  // Quem está ouvindo a ligação, sem falar (#3890): [{ userId, nome }].
  ouvintes: (data.ouvintes || []).map(o => ({
    userId: o.user_id,
    nome: o.nome,
  })),
  // Espera e passar para colega (#3512). O motor da caixa sabe pôr em espera: sem isso, os botões não aparecem.
  espera: data.espera === true,
  podePassar: data.pode_passar === true,
  emEsperaDesde: data.em_espera_desde ? data.em_espera_desde * 1000 : null,
  // Quando o painel mudou a espera pela última vez (s): aviso de espera mais velho que isto é descartado.
  esperaMudouEm: data.espera_mudou_em ?? null,
  // 'espera' | 'retomar' | '': pedido ao servidor ainda sem resposta.
  aguardando: '',
  esperaFalhou: false,
  colegas: [],
  ficouOcupado: '',
  ocupadoId: null,
  modoPassagem: 'direto',
  // Quando a passagem começou a tocar para o colega (ms), para a barra de 30 s.
  passagemDesde: null,
  // A passagem voltou: 'nao_atendeu' | 'agora_nao' | 'nao_deu' (some em 10 s).
  avisoDeVolta: '',
  // Reconectando: para onde o cartão volta quando o áudio abrir (a espera e a passagem que mudam no meio o atualizam).
  voltaPara: '',
  passada: false,
  // Do lado do colega que recebe: quem passou, a última mensagem do cliente e por que não aconteceu.
  passadaPor: '',
  ultimaMensagem: null,
  motivoDesfeita: '',
  // #3530: a agente de IA que atende se ninguém atender (o nome) e quando (ms); e se quem atendeu foi ela. Vêm já no
  // toque (e em quem abre a página com a ligação tocando): o cartão nunca abre com "Recusar" numa ligação que ela atende.
  agente: data.agente || '',
  agenteAte: data.agente_ate ? data.agente_ate * 1000 : null,
  agenteIa: false,
  dona: data.agente_dona || '',
  donaId: data.agente_dona_id || null,
});

// A passagem não aconteceu e o cliente voltou para quem passou: a linha do cartão dele.
const AVISO_DE_VOLTA = {
  nao_atendeu: 'nao_atendeu',
  nao_pode: 'agora_nao',
  saiu: 'agora_nao',
  falhou: 'nao_deu',
};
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
  // O colega que ia receber a ligação: ela não chegou a ele.
  if (ligacao.passadaPor && !EM_CURSO.includes(ligacao.estado))
    return ESTADOS.PASSAGEM_DESFEITA;
  // Na ligação feita (#3509), duração no fim também é conversa: o aviso de que o cliente atendeu pode ter se perdido.
  const conversaram =
    ligacao.fimProvisorio ||
    [ESTADOS.EM_LIGACAO, ESTADOS.RECONECTANDO, ...CLIENTE_NA_MUSICA].includes(
      ligacao.estado
    ) ||
    Boolean(ligacao.saida && data.duration_seconds > 0);
  if (conversaram) {
    if (data.em_espera) return ESTADOS.DESLIGOU_EM_ESPERA;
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

// Para onde o cartão volta quando o áudio reconectar. Com o cliente na música, para lá; a página recarregada já volta
// reconectando, com o destino que o servidor deu (a passagem em curso, #3599).
export const destinoDaReconexao = ligacao => {
  if (CLIENTE_NA_MUSICA.includes(ligacao.estado)) return ligacao.estado;
  if (ligacao.estado === ESTADOS.RECONECTANDO && ligacao.voltaPara)
    return ligacao.voltaPara;
  return ligacao.emEsperaDesde ? ESTADOS.EM_ESPERA : ESTADOS.EM_LIGACAO;
};

// Para onde o cartão vai quando o áudio abre. Na reconexão, a espera ou a passagem que mudou enquanto o áudio abria
// vale mais que o destino de antes, e o cartão que já saiu de "reconectando" (o colega ficou com a ligação, a ligação
// acabou) fica onde o aviso o pôs: null.
export const estadoAoAbrirOAudio = (atual, depois, reconexao = false) => {
  const reconectando = atual?.estado === ESTADOS.RECONECTANDO;
  if (reconexao && !reconectando) return null;
  return reconectando && atual.voltaPara ? atual.voltaPara : depois;
};

// Só muda o cartão que ainda esperava o fim: os já encerrados ficam como estão.
const ESPERA_O_FIM = [...AINDA_TOCANDO, ...EM_CURSO];

export const useLigacoesWahaStore = defineStore('ligacoesWaha', {
  // `falas`: o que é dito nas ligações que a agente de IA atendeu (#3530), por `call_id` do motor, para a linha da
  // ligação na conversa mostrar ao vivo. Fica depois do fim (#3606, P6): a linha segue mostrando "Tudo o que foi dito"
  // até a gravação e o resumo chegarem.
  state: () => ({ ligacoes: [], falas: {} }),

  getters: {
    emCurso: state => state.ligacoes.find(l => EM_CURSO.includes(l.estado)),
  },

  actions: {
    tocou(data) {
      if (this.ligacoes.some(l => l.id === data.id)) return;
      this.ligacoes.unshift(daLigacao(data));
    },

    // A ligação em curso de quem recarregou a página: volta reconectando (e para a espera, se o cliente estava nela).
    // A feita pelo atendente (#3509) volta como feita, com as ações e as mensagens prontas dela. A passagem que ele
    // começou (#3599) volta com ela: chamando o colega, ou conversando com ele no falar antes.
    retomar(data) {
      this.remover(data.id);
      const { passagem } = data;
      this.ligacoes.unshift({
        ...daLigacao(data),
        ...(data.direction === 'outbound' && { saida: {} }),
        estado: ESTADOS.RECONECTANDO,
        inicio: data.started_at ? data.started_at * 1000 : Date.now(),
        ...(passagem && {
          voltaPara:
            passagem.fase === 'falando'
              ? ESTADOS.FALANDO_COM_COLEGA
              : ESTADOS.PASSANDO,
          colega: passagem.colega || '',
          modoPassagem: passagem.modo || 'direto',
          passagemDesde: passagem.desde ? passagem.desde * 1000 : null,
        }),
      });
    },

    // Os avisos da passagem (voice_call.passagem, #3512), só para quem participa dela.
    passagem(data) {
      if (data.tipo === 'chegou') {
        this.remover(data.id);
        this.ligacoes.unshift({
          ...daLigacao(data),
          passadaPor: data.de_nome || '',
          modoPassagem: data.modo || 'direto',
          ultimaMensagem: data.ultima_mensagem || null,
        });
        return;
      }
      const ligacao = this.ligacoes.find(l => l.id === data.id);
      if (!ligacao) return;
      const recebo = Boolean(ligacao.passadaPor);
      if (data.tipo === 'atendida' && recebo && data.colega) {
        Object.assign(ligacao, {
          estado: ESTADOS.POR_COLEGA,
          colega: data.colega,
        });
      } else if (data.tipo === 'falando' && !recebo) {
        // Reconectando (a página recarregou no meio da passagem, #3599): o cartão vai para lá quando o áudio abrir.
        Object.assign(ligacao, {
          ...(ligacao.estado === ESTADOS.RECONECTANDO
            ? { voltaPara: ESTADOS.FALANDO_COM_COLEGA }
            : { estado: ESTADOS.FALANDO_COM_COLEGA }),
          colega: data.colega || ligacao.colega,
        });
      } else if (data.tipo === 'passada' && recebo) {
        // Quem recebeu agora está com a ligação.
        Object.assign(ligacao, {
          estado: ESTADOS.EM_LIGACAO,
          passadaPor: '',
          emEsperaDesde: null,
        });
      } else if (data.tipo === 'passada') {
        Object.assign(ligacao, {
          estado: ESTADOS.POR_COLEGA,
          passada: true,
          colega: data.colega || ligacao.colega,
          emEsperaDesde: null,
        });
      } else if (data.tipo === 'desfeita') {
        this.desfeita(ligacao, data);
      } else if (data.tipo === 'espera') {
        this.esperaDoMotor(ligacao, data.em_espera_desde, data.mudou_em);
      }
    },

    // O motor diz que a espera é outra: a resposta do "pôr em espera" (ou do "voltar para o cliente") se perdeu no
    // caminho, e o cartão ficou dizendo o contrário do que o cliente ouve. Aviso feito antes da última mudança que o
    // cartão conhece (a ligação foi lida antes do "pôr em espera", por exemplo) não vale.
    esperaDoMotor(ligacao, desde, mudouEm = null) {
      // Sem `mudouEm`, o aviso foi feito com a ligação lida antes de qualquer mudança: é mais velho que qualquer uma.
      if (
        ligacao.esperaMudouEm != null &&
        (mudouEm == null || mudouEm < ligacao.esperaMudouEm)
      )
        return;
      const emEsperaDesde = desde ? desde * 1000 : null;
      const para = emEsperaDesde ? ESTADOS.EM_ESPERA : ESTADOS.EM_LIGACAO;
      if (ligacao.estado === ESTADOS.RECONECTANDO) {
        Object.assign(ligacao, {
          emEsperaDesde,
          voltaPara: para,
          esperaMudouEm: mudouEm ?? ligacao.esperaMudouEm,
        });
        return;
      }
      const de = emEsperaDesde ? ESTADOS.EM_LIGACAO : ESTADOS.EM_ESPERA;
      if (ligacao.estado !== de) return;
      Object.assign(ligacao, {
        estado: para,
        emEsperaDesde,
        esperaMudouEm: mudouEm ?? ligacao.esperaMudouEm,
        esperaFalhou: false,
        aguardando: '',
      });
    },

    desfeita(ligacao, data) {
      if (ligacao.passadaPor) {
        Object.assign(ligacao, {
          estado: ESTADOS.PASSAGEM_DESFEITA,
          motivoDesfeita:
            data.motivo === 'cliente_desligou' ? 'cliente_desligou' : 'voltou',
        });
        return;
      }
      // Reconectando: o cartão volta para a ligação (não para a música) quando o áudio abrir.
      const reconectando = ligacao.estado === ESTADOS.RECONECTANDO;
      if (!reconectando && !CLIENTE_NA_MUSICA.includes(ligacao.estado)) return;
      Object.assign(ligacao, {
        ...(reconectando
          ? { voltaPara: ESTADOS.EM_LIGACAO }
          : { estado: ESTADOS.EM_LIGACAO }),
        emEsperaDesde: null,
        passagemDesde: null,
        aguardando: '',
        colega: data.colega || ligacao.colega,
        avisoDeVolta: AVISO_DE_VOLTA[data.motivo] || '',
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
        // Espera e passar (#3512) valem também na ligação feita.
        espera: data.espera === true,
        podePassar: data.pode_passar === true,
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
        dona: data.dona ?? ligacao.dona,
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
        motivoDesfeita:
          estado === ESTADOS.PASSAGEM_DESFEITA
            ? 'cliente_desligou'
            : ligacao.motivoDesfeita,
        fimProvisorio: false,
        duracaoFinal:
          ligacao.inicio || data.duration_seconds > 0 ? duracao : null,
        pequeno: false,
      });
    },

    // #3890: a lista de quem está ouvindo mudou.
    ouvintes(data) {
      const ligacao = this.ligacoes.find(l => l.id === data.id);
      if (!ligacao) return;
      ligacao.ouvintes = (data.ouvintes || []).map(o => ({
        userId: o.user_id,
        nome: o.nome,
      }));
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
