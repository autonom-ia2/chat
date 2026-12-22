// #4012 — as perguntas prontas do Direct: lê o Instagram ao abrir, espera a publicação e tenta de novo sozinha o que não deu.
import { onBeforeUnmount, onMounted, ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';

export const ESPERA_DA_PUBLICACAO = 2000;
export const ESPERA_DO_INSTAGRAM = 15000;
export const NOVA_LEITURA = 10000;

export function usePerguntasProntas({ caixaId, podeMudar, caiu }) {
  const dados = ref(null);
  // '' enquanto a primeira leitura não volta; depois 'ok', 'falhou' ou 'entrar'.
  const leitura = ref('');
  // Leituras seguidas que não deram: na segunda, a tela leva ao suporte.
  const falhasDaLeitura = ref(0);
  const relendo = ref(false);
  let relogio = null;
  let desmontada = false;

  const daquiA = (tempo, tarefa) => {
    clearTimeout(relogio);
    if (!desmontada) relogio = setTimeout(tarefa, tempo);
  };

  // A publicação é do servidor: a tela só acompanha, e some sozinha o aviso quando entra.
  const acompanhar = () => {
    const estado = dados.value?.estado;
    if (!['publicando', 'falhou'].includes(estado)) return;
    daquiA(
      estado === 'publicando' ? ESPERA_DA_PUBLICACAO : ESPERA_DO_INSTAGRAM,
      async () => {
        try {
          const { data } = await InboxesAPI.perguntasDoInstagram(caixaId());
          if (!desmontada) dados.value = data;
        } catch {
          // Sem internet agora: a próxima volta confere.
        }
        acompanhar();
      }
    );
  };

  const guardar = data => {
    dados.value = data;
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
    clearTimeout(relogio);
    if (caiu()) {
      leitura.value = 'entrar';
      try {
        guardar((await InboxesAPI.perguntasDoInstagram(caixaId())).data);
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
      if (desmontada) return;
      guardar(completos);
      leitura.value = resultado;
    } catch {
      if (desmontada) return;
      leitura.value = 'falhou';
    } finally {
      relendo.value = false;
    }
    falhasDaLeitura.value =
      leitura.value === 'falhou' ? falhasDaLeitura.value + 1 : 0;
    if (leitura.value === 'falhou') daquiA(NOVA_LEITURA, conferir);
  };

  // As três escritas devolvem se deu; a tela diz o que houve.
  const escrever = async chamada => {
    clearTimeout(relogio);
    try {
      const { data } = await chamada(caixaId());
      if (!desmontada) guardar(data);
      return true;
    } catch {
      acompanhar();
      return false;
    }
  };
  const publicar = perguntas =>
    escrever(id => InboxesAPI.publicarPerguntasDoInstagram(id, perguntas));
  const ficar = () => escrever(id => InboxesAPI.ficarComAsDoInstagram(id));
  const tirar = () => escrever(id => InboxesAPI.tirarPerguntasDoInstagram(id));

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
