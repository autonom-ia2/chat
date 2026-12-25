import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import MessageAPI from 'dashboard/api/inbox/message';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';

// O teste do agente (#4087): alguém manda o "oi", e só essa conversa é
// respondida. A tela pergunta ao servidor como está e segue sozinha.
//
// situacao: '' (perguntando) | sem_teste | esperando | respondendo |
// respondeu | ligado
const INTERVALO = 3000;
const DEMORA = 60 * 1000;

export const useTeste = inboxId => {
  const estado = ref({ situacao: '' });
  const demorou = ref(false);
  const ocupado = ref(false);
  // Ela já pediu a resposta de novo, e continua sem resposta.
  const elaPediu = ref(false);
  const insistiu = computed(() => demorou.value && elaPediu.value);

  let relogio = null;
  let daDemora = null;
  let saiu = false;
  // O Guia já pediu a resposta de novo por ela neste teste.
  let jaPediu = false;
  // As mensagens que o Guia já reenviou: cada uma, uma vez.
  const reenviadas = new Set();
  let semTempo = false;
  // Só a resposta do último pedido vale: a de uma conferência antiga não
  // desfaz o que ela acabou de tocar.
  let vez = 0;

  // A resposta reenviada chegou depois: o tempo da primeira não vale.
  const mostrar = novo => {
    estado.value = semTempo ? { ...novo, segundos: undefined } : novo;
  };
  const pedir = async (...pedido) => {
    vez += 1;
    const minha = vez;
    const novo = await PrimeirosPassosAPI.teste(inboxId, ...pedido).catch(
      () => null
    );
    return { novo, vale: Boolean(novo) && !saiu && minha === vez };
  };
  const conferir = async () => {
    const { novo, vale } = await pedir();
    if (vale) mostrar(novo);
  };

  // Respondeu, e continua: a resposta pode vir em mais de uma mensagem.
  const anda = () =>
    ['esperando', 'respondendo', 'respondeu'].includes(estado.value.situacao);
  const agendar = () => {
    clearTimeout(relogio);
    if (saiu || !anda()) return;
    relogio = setTimeout(async () => {
      if (!document.hidden && !ocupado.value) await conferir();
      agendar();
    }, INTERVALO);
  };

  // O que ela tocou. Sem rede, a tela fica como está e ela toca de novo.
  const fazer = async (...pedido) => {
    if (ocupado.value) return null;
    ocupado.value = true;
    const { novo, vale } = await pedir(...pedido);
    // Antes de mostrar: a cena nova pode pedir outra coisa em seguida.
    ocupado.value = false;
    if (vale) mostrar(novo);
    agendar();
    return novo;
  };

  const reenviar = (conversa, ids) => {
    ids.forEach(id => reenviadas.add(id));
    return ids.reduce(
      (antes, id) =>
        antes.then(() => MessageAPI.retry(conversa, id).catch(() => null)),
      Promise.resolve()
    );
  };

  // A resposta existe e o WhatsApp não entregou: reenvia a mesma, em ordem.
  // Sem nenhuma, o agente responde de novo.
  const pedirDeNovo = async (dados = undefined) => {
    const {
      conversa,
      nao_sairam: naoSairam = [],
      na_duvida: naDuvida = [],
    } = estado.value;
    const falharam = [...naoSairam, ...naDuvida].sort((a, b) => a - b);
    if (!falharam.length) {
      await fazer('post', 'tentar', dados);
      return;
    }
    if (ocupado.value) return;
    ocupado.value = true;
    semTempo = true;
    await reenviar(conversa, falharam);
    ocupado.value = false;
    await conferir();
    agendar();
  };

  // Demorou: o Guia pede a resposta de novo sozinho, uma vez. Só se demorar
  // outra vez ela vê o botão.
  const contarDemora = () => {
    clearTimeout(daDemora);
    demorou.value = false;
    if (estado.value.situacao === 'esperando') {
      jaPediu = false;
      semTempo = false;
    }
    if (estado.value.situacao !== 'respondendo') elaPediu.value = false;
    if (saiu || estado.value.situacao !== 'respondendo') return;
    daDemora = setTimeout(async () => {
      if (jaPediu) {
        demorou.value = true;
        return;
      }
      jaPediu = true;
      await pedirDeNovo({ sozinho: true });
      contarDemora();
    }, DEMORA);
  };
  watch(() => estado.value.situacao, contarDemora);
  // Pode ter saído ou não: o Guia não repete por conta própria. Ela vê o
  // botão, porque é ela que sabe se chegou.
  watch(estado, ({ situacao, na_duvida: naDuvida = [] }) => {
    if (situacao !== 'respondendo' || !naDuvida.length) return;
    clearTimeout(daDemora);
    jaPediu = true;
    demorou.value = true;
  });
  // Chegou só uma parte da resposta: o Guia reenvia o resto por trás, sem
  // ocupar o botão de ligar.
  watch(estado, ({ situacao, conversa, nao_sairam: naoSairam = [] }) => {
    if (situacao !== 'respondeu') return;
    reenviar(
      conversa,
      naoSairam.filter(id => !reenviadas.has(id))
    );
  });

  // Voltou do WhatsApp: mostra na hora o que chegou.
  const voltouParaCa = () => {
    if (!document.hidden && anda() && !ocupado.value) conferir();
  };
  onMounted(() => document.addEventListener('visibilitychange', voltouParaCa));
  onBeforeUnmount(() => {
    saiu = true;
    document.removeEventListener('visibilitychange', voltouParaCa);
    clearTimeout(relogio);
    clearTimeout(daDemora);
  });

  return {
    estado,
    demorou,
    insistiu,
    ocupado,
    comecar: async () => {
      // A rede falhou: mais duas vezes antes de seguir sem o teste.
      const comecou =
        (await fazer('post')) || (await fazer('post')) || (await fazer('post'));
      if (!comecou && !saiu) estado.value = { situacao: 'sem_teste' };
    },
    escolher: conversa => fazer('patch', '', { conversa }),
    desfazer: () => fazer('patch'),
    mandar: () => fazer('post', 'mandar'),
    ligar: () => fazer('post', 'ligar'),
    tentar: async () => {
      jaPediu = true;
      await pedirDeNovo();
      elaPediu.value = true;
      contarDemora();
    },
  };
};
