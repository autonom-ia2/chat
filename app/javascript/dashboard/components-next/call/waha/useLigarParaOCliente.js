// O fluxo da ligação feita pelo atendente (#3509), fora da JanelaDaLigacaoWaha para ela mudar pouco. O botão Ligar
// põe no store um cartão "abrindo o microfone" (`pedirLigacao`); daqui:
//   microfone → POST waha_calls → o cartão troca para o id do registro e "chamando" → o áudio conecta já tocando,
//   com o "tu… tu…" local → o status do motor no próprio socket (peer_ringing, in_progress, fim) muda o cartão.
// O servidor também avisa (voice_call.accepted e .ended): quem chegar primeiro vale, o store ignora o repetido.
// "Mandar mensagem" só põe o texto na caixa de escrever: nada sai sozinho (regra do Rodrigo).
import { onBeforeUnmount, watch } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import {
  ERRO_DO_MICROFONE,
  abrirMicrofone,
  conectar,
  fecharAudio,
  motivoDoErroDoMicrofone,
} from 'dashboard/composables/audioDaLigacaoWaha';
import { ESTADOS, CHAMANDO_O_CLIENTE, SEM_RESPOSTA } from './estados';

// Se o motor e o servidor não avisarem o fim, o cartão "chamando" não fica para sempre (o motor desiste antes): o
// cartão diz "não atendeu" e o servidor desliga, para o celular do cliente não seguir tocando para ninguém.
const LIMITE_DE_CHAMADA_MS = 2 * 60 * 1000;
const TERMINAIS = ['completed', 'no_answer', 'rejected', 'failed'];

const ESTADO_DO_MICROFONE = {
  [ERRO_DO_MICROFONE.BLOQUEADO]: ESTADOS.MICROFONE_BLOQUEADO,
  [ERRO_DO_MICROFONE.SEM_MICROFONE]: ESTADOS.SEM_MICROFONE,
  [ERRO_DO_MICROFONE.OCUPADO]: ESTADOS.MICROFONE_OCUPADO,
};

// O `error` da API quando o cliente não foi chamado.
const ESTADO_DO_ERRO = {
  sem_whatsapp: ESTADOS.SEM_WHATSAPP,
  caixa_desconectada: ESTADOS.CAIXA_DESCONECTADA,
  limite: ESTADOS.LIMITE,
  em_ligacao: ESTADOS.JA_EM_LIGACAO,
};

// A mensagem pronta do "Mandar mensagem": nunca diz que tentou ligar quando o cliente não foi chamado.
export const rascunhoDaSaida = estado => {
  if (estado === ESTADOS.OCUPADO) return 'RASCUNHO_OCUPADO';
  if (SEM_RESPOSTA.includes(estado)) return 'RASCUNHO_SEM_RESPOSTA';
  if ([ESTADOS.CAIU, ESTADOS.SEM_SOM].includes(estado)) return 'RASCUNHO_CAIU';
  return 'RASCUNHO_QUERO_LIGAR';
};

// O "tu… tu…" de chamada do Brasil (425 Hz, 1 s ligado e 4 s desligado), gerado aqui: nada de arquivo novo.
const tomDeChamada = () => {
  let contexto = null;
  let relogio = null;
  const bip = () => {
    const oscilador = contexto.createOscillator();
    const volume = contexto.createGain();
    oscilador.frequency.value = 425;
    volume.gain.value = 0.08;
    oscilador.connect(volume).connect(contexto.destination);
    oscilador.start();
    oscilador.stop(contexto.currentTime + 1);
  };
  return {
    tocar() {
      if (relogio) return;
      contexto ||= new AudioContext();
      bip();
      relogio = setInterval(bip, 5000);
    },
    parar() {
      clearInterval(relogio);
      relogio = null;
    },
  };
};

// `aoFecharOAudio(ligacao, codigo)` e `aoEntrarNaLigacao(ligacao)` são os da Janela (os mesmos da recebida).
export const useLigarParaOCliente = ({
  ligacoes,
  aoFecharOAudio,
  aoEntrarNaLigacao,
  // A caixa tem modelo do WhatsApp para mandar fora da janela de 24 horas (#3748): (inboxId) => boolean.
  temModelo = () => false,
}) => {
  const atual = id => ligacoes.ligacoes.find(l => l.id === id);
  const mudar = (id, mudancas) => ligacoes.mudar(id, mudancas);
  const iniciadas = new Set();
  const limites = new Map();

  const terminou = (id, call) =>
    ligacoes.terminou({
      id,
      end_reason: call.reason,
      duration_seconds: call.durationSeconds ?? null,
      // O cliente desligou na música (#3512): o cartão diz isso, como no aviso do servidor.
      em_espera: call.onHold === true,
    });

  // O status do motor que chega pelo próprio socket do áudio.
  const aoStatus = id => call => {
    const ligacao = atual(id);
    if (!ligacao) return;
    // Contrato da #3509: `ringing` com `reason: peer_ringing` = um aparelho do cliente confirmou.
    const tocandoNoCliente =
      call.status === 'ringing' && call.reason === 'peer_ringing';
    if (tocandoNoCliente && ligacao.estado === ESTADOS.CHAMANDO)
      mudar(id, { estado: ESTADOS.TOCANDO_NO_CLIENTE });
    else if (call.status === 'in_progress') ligacoes.atendida({ id }, null);
    else if (TERMINAIS.includes(call.status)) terminou(id, call);
  };

  const naoSaiu = (id, estado, extra = {}) => {
    if (!atual(id)) return;
    mudar(id, { estado, ...extra });
    if (!ligacoes.emCurso) fecharAudio();
  };

  const erroDaApi = (id, erro) => {
    const corpo = erro?.response?.data || {};
    const ligacao = atual(id);
    naoSaiu(id, ESTADO_DO_ERRO[corpo.error] || ESTADOS.NAO_LIGOU, {
      saida: {
        ...ligacao?.saida,
        podeReconectar: Boolean(corpo.reconnect_via),
        caminho: corpo.reconnect_via || null,
        quemReconecta: corpo.ask_names || [],
        // Caixa oficial com o Híbrido (#3748): só a ligação parou; a mensagem sai se a janela de 24 horas está aberta,
        // e o modelo sai pela oficial com ela fechada.
        hibrido: corpo.hybrid === true,
        mensagemSai: corpo.messages_still_go === true,
        temModelo: temModelo(ligacao?.inboxId),
        // Já em ligação (em outra aba ou aparelho): qual, para "Abrir a ligação".
        outra: corpo.outra || null,
      },
    });
  };

  // O servidor achou o endereço do cliente, mas a consulta demorou e ele não ligou no mesmo pedido (#3564,
  // `tentar_ja`): o mesmo pedido, uma vez mais, já sai pelo endereço guardado. Quem ligou não vê falha nenhuma.
  const pedirAoServidor = async (ligacao, tentativa = 1) => {
    try {
      return await LigacoesWahaAPI.ligar(
        ligacao.conversationDisplayId,
        ligacao.ref
      );
    } catch (erro) {
      const deNovo =
        tentativa === 1 &&
        erro?.response?.data?.error === 'tentar_ja' &&
        atual(ligacao.id);
      if (!deNovo) throw erro;
      return pedirAoServidor(ligacao, 2);
    }
  };

  const iniciar = async ligacao => {
    const provisorio = ligacao.id;
    iniciadas.add(provisorio);
    // O microfone abre antes de chamar: sem ele, o cliente atenderia para o silêncio.
    try {
      await abrirMicrofone();
    } catch (erro) {
      if (atual(provisorio)?.estado === ESTADOS.ABRINDO_MICROFONE)
        naoSaiu(provisorio, ESTADO_DO_MICROFONE[motivoDoErroDoMicrofone(erro)]);
      return;
    }
    // Cancelou enquanto o navegador perguntava do microfone: o cliente não é chamado.
    if (atual(provisorio)?.estado !== ESTADOS.ABRINDO_MICROFONE) {
      if (!ligacoes.emCurso) fecharAudio();
      return;
    }
    // O microfone abriu: até o servidor responder (a consulta do número leva até 12 s, #3564), o cartão diz que está
    // preparando a ligação, e não pede mais o microfone.
    mudar(provisorio, {
      saida: { ...atual(provisorio).saida, microfonePronto: true },
    });
    let resposta;
    try {
      ({ data: resposta } = await pedirAoServidor(ligacao));
    } catch (erro) {
      if (atual(provisorio)) erroDaApi(provisorio, erro);
      else if (!ligacoes.emCurso) fecharAudio();
      return;
    }
    const id = resposta.call.id;
    // Cancelou enquanto o servidor chamava: desliga a que acabou de sair.
    if (!atual(provisorio)) {
      LigacoesWahaAPI.desligar(id).catch(() => {});
      if (!ligacoes.emCurso) fecharAudio();
      return;
    }
    ligacoes.registrada(provisorio, resposta.call);
    // O motor andou antes da resposta (a ligação achada depois de um pedido sem resposta): o cartão já começa nele.
    if (TERMINAIS.includes(resposta.call.estado)) {
      ligacoes.terminou({
        id,
        end_reason: resposta.call.end_reason,
        duration_seconds: resposta.call.duration_seconds ?? null,
      });
      if (!ligacoes.emCurso) fecharAudio();
      return;
    }
    if (resposta.call.estado === 'in_progress')
      ligacoes.atendida({ id, started_at: resposta.call.started_at }, null);
    limites.set(
      id,
      setTimeout(() => {
        limites.delete(id);
        if (!CHAMANDO_O_CLIENTE.includes(atual(id)?.estado)) return;
        ligacoes.terminou({ id, end_reason: 'ringing_timeout' });
        LigacoesWahaAPI.desligar(id, { semResposta: true }).catch(() => {});
        if (!ligacoes.emCurso) fecharAudio();
      }, LIMITE_DE_CHAMADA_MS)
    );
    try {
      await conectar(resposta.audio_url, {
        aoStatus: aoStatus(id),
        aoFechar: (codigo, motivo) => aoFecharOAudio(atual(id), codigo, motivo),
        aoTrocarMicrofone: () => mudar(id, { foneTrocado: true }),
      });
    } catch (_) {
      // Sem áudio, o cliente atenderia para o silêncio: cancela e diz que não saiu.
      LigacoesWahaAPI.desligar(id).catch(() => {});
      naoSaiu(id, ESTADOS.NAO_LIGOU);
    }
  };

  // Começa cada cartão novo pedido pelo botão Ligar.
  watch(
    () =>
      ligacoes.ligacoes
        .filter(
          l =>
            l.saida &&
            l.estado === ESTADOS.ABRINDO_MICROFONE &&
            !iniciadas.has(l.id)
        )
        .map(l => l.id),
    ids => ids.forEach(id => iniciar(atual(id))),
    { immediate: true }
  );

  // O "tu… tu…" enquanto chama; em ligação, marca para voltar se a página recarregar.
  const tom = tomDeChamada();
  watch(
    () => ligacoes.emCurso,
    emCurso => {
      if (emCurso?.saida && CHAMANDO_O_CLIENTE.includes(emCurso.estado))
        tom.tocar();
      else tom.parar();
      if (emCurso?.saida && emCurso.estado === ESTADOS.EM_LIGACAO)
        aoEntrarNaLigacao(emCurso);
    },
    { deep: true }
  );

  onBeforeUnmount(() => {
    tom.parar();
    limites.forEach(clearTimeout);
  });

  // Tentar de novo: um cartão novo para a mesma conversa (outro ref).
  const ligarDeNovo = ligacao => {
    ligacoes.remover(ligacao.id);
    ligacoes.pedirLigacao({
      ref: crypto.randomUUID(),
      conversationDisplayId: ligacao.conversationDisplayId,
      inboxId: ligacao.inboxId,
      caixa: ligacao.caixa,
      contato: ligacao.contato,
    });
  };

  const cancelar = ligacao => {
    ligacoes.remover(ligacao.id);
    // Ainda sem registro: o servidor fica sabendo pelo `ref` e não liga (#3564); se já tiver ligado, o pedido em
    // andamento vê o cartão sumir e desliga sozinho.
    if (typeof ligacao.id === 'number')
      LigacoesWahaAPI.desligar(ligacao.id).catch(() => {});
    else LigacoesWahaAPI.desistir(ligacao.ref).catch(() => {});
    if (!ligacoes.emCurso) fecharAudio();
  };

  return { ligarDeNovo, cancelar };
};
