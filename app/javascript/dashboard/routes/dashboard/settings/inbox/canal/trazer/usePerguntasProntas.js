// #4012 — as perguntas prontas do Direct: lê o Instagram ao abrir, espera a publicação e tenta de novo sozinha o que não deu.
import { onBeforeUnmount, onMounted, ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';

export const ESPERA_DA_PUBLICACAO = 2000;
export const ESPERA_DO_INSTAGRAM = 15000;
// Quantas voltas curtas antes de espaçar: uma publicação que demora mais de um minuto não precisa de pressa.
export const VOLTAS_CURTAS = 30;
// Cada vez mais espaçadas: a Meta aceita 10 chamadas a cada 10 minutos, e insistir manteria o canal bloqueado.
export const NOVAS_LEITURAS = [10000, 60000, 120000];

export function usePerguntasProntas({ caixaId, podeMudar, caiu }) {
  const dados = ref(null);
  // '' enquanto a primeira leitura não volta; depois 'ok', 'falhou' ou 'entrar'.
  const leitura = ref('');
  // Leituras seguidas que não deram: na segunda, a tela leva ao suporte.
  const falhasDaLeitura = ref(0);
  const relendo = ref(false);
  let relogio = null;
  let desmontada = false;
  // Cada pedido tem o seu número: a resposta de um pedido velho não apaga a do novo.
  let pedido = 0;
  const novoPedido = () => {
    clearTimeout(relogio);
    pedido += 1;
    return pedido;
  };
  const vale = numero => !desmontada && numero === pedido;

  let voltas = 0;
  const daquiA = (tempo, tarefa) => {
    clearTimeout(relogio);
    if (!desmontada) relogio = setTimeout(tarefa, tempo);
  };

  // A publicação é do servidor: a tela só acompanha, e some sozinha o aviso quando entra.
  const acompanhar = () => {
    const estado = dados.value?.estado;
    if (!['publicando', 'falhou'].includes(estado)) return;
    const curta = estado === 'publicando' && voltas < VOLTAS_CURTAS;
    daquiA(curta ? ESPERA_DA_PUBLICACAO : ESPERA_DO_INSTAGRAM, async () => {
      voltas += 1;
      const este = novoPedido();
      try {
        const { data } = await InboxesAPI.perguntasDoInstagram(caixaId());
        if (vale(este)) dados.value = data;
        // O login caiu no meio: esperar não resolve.
        if (vale(este) && data.entrar) {
          leitura.value = 'entrar';
          return;
        }
      } catch {
        // Sem internet agora: a próxima volta confere.
      }
      if (vale(este)) acompanhar();
    });
  };

  const guardar = data => {
    dados.value = data;
    voltas = 0;
    acompanhar();
  };

  // As primeiras perguntas, escritas pela IA. Se ela não puder, ficam as gerais que já vieram.
  const pedirSugestao = async data => {
    if (!data.falta_escrever || !podeMudar()) return data;
    try {
      const resposta = await InboxesAPI.escreverPerguntasDoInstagram(caixaId());
      return { ...resposta.data, no_instagram: data.no_instagram };
    } catch {
      return data;
    }
  };

  const conferir = async () => {
    const este = novoPedido();
    if (caiu()) {
      leitura.value = 'entrar';
      relendo.value = false;
      try {
        const { data } = await InboxesAPI.perguntasDoInstagram(caixaId());
        if (vale(este)) guardar(data);
      } catch {
        // O cartão do topo já diz o que fazer; a lista aparece depois de entrar de novo.
      }
      return;
    }
    relendo.value = true;
    try {
      const { data } = await InboxesAPI.conferirPerguntasDoInstagram(caixaId());
      const { leitura: resultado, ...resto } = data;
      const completos = resultado === 'ok' ? await pedirSugestao(resto) : resto;
      if (!vale(este)) return;
      guardar(completos);
      leitura.value = resultado;
    } catch {
      if (!vale(este)) return;
      leitura.value = 'falhou';
    }
    relendo.value = false;
    falhasDaLeitura.value =
      leitura.value === 'falhou' ? falhasDaLeitura.value + 1 : 0;
    if (leitura.value === 'falhou')
      daquiA(
        NOVAS_LEITURAS[falhasDaLeitura.value - 1] || NOVAS_LEITURAS.at(-1),
        conferir
      );
  };

  // Publicar e ficar devolvem se deu; a tela diz o que houve.
  const escrever = async chamada => {
    const este = novoPedido();
    relendo.value = false;
    try {
      const { data } = await chamada(caixaId());
      if (vale(este)) guardar(data);
      return true;
    } catch {
      if (vale(este)) acompanhar();
      return false;
    }
  };
  const publicar = perguntas =>
    escrever(id => InboxesAPI.publicarPerguntasDoInstagram(id, perguntas));
  const ficar = () => escrever(id => InboxesAPI.ficarComAsDoInstagram(id));
  // 'saiu' | 'continuam' | 'nao_sabemos' | 'nao_vimos' | 'mudaram' (e as novas já estão na tela) | 'entrar'. A resposta do
  // nosso servidor pode se perder com as perguntas já fora: o que ele guardou diz.
  const tirar = async vistas => {
    const este = novoPedido();
    let resultado = 'saiu';
    try {
      const { data } = await InboxesAPI.tirarPerguntasDoInstagram(
        caixaId(),
        vistas
      );
      if (vale(este)) guardar(data);
    } catch (erro) {
      resultado = erro.response?.data?.error || 'nao_sabemos';
    }
    // A tela troca para o aviso de entrar de novo, que é o que resolve.
    if (resultado === 'entrar' && vale(este)) leitura.value = 'entrar';
    if (resultado === 'mudaram' && vale(este)) {
      await conferir();
      if (leitura.value !== 'ok')
        return leitura.value === 'entrar' ? 'entrar' : 'nao_vimos';
    }
    if (resultado !== 'nao_sabemos') return resultado;
    try {
      const { data } = await InboxesAPI.perguntasDoInstagram(caixaId());
      if (data.estado !== 'retirada') return 'nao_sabemos';
      if (vale(este)) guardar(data);
      return 'saiu';
    } catch {
      return 'nao_sabemos';
    }
  };

  // [] quando a IA não escreveu.
  const escreverOutras = async outrasQueNao => {
    try {
      const { data } = await InboxesAPI.escreverPerguntasDoInstagram(
        caixaId(),
        outrasQueNao
      );
      return data.escritas || [];
    } catch {
      return [];
    }
  };

  onMounted(conferir);
  onBeforeUnmount(() => {
    desmontada = true;
    clearTimeout(relogio);
  });

  return {
    dados,
    leitura,
    falhasDaLeitura,
    relendo,
    conferir,
    publicar,
    ficar,
    tirar,
    escreverOutras,
  };
}
