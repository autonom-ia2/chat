// #3651 PR 2 — conectar o WhatsApp oficial pelo Facebook, sem tela: a janela, a criação do canal e cada caminho que não
// conecta. Saiu do ConectarPeloFacebook.vue sem mudar nada, para os Primeiros passos com o Guia (#4087) usarem a mesma
// lógica com o desenho deles.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  useWhatsappEmbeddedSignup,
  SIGNUP_TIMEOUT_CODE,
} from 'dashboard/composables/useWhatsappEmbeddedSignup';
import whatsappChannel from 'dashboard/api/channel/whatsappChannel';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { soDigitosDoTelefone } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { setupFacebookSdk } from '../../channels/whatsapp/utils';
import { useJanelaEscondida } from './useJanelaEscondida';

// `foraDoAr`: a Meta suspendeu a criação de canais pelo Facebook. `aoConectar(id)`: o canal existe e está na lista.
// `insistir`: depois de pedir para tentar de novo, continua olhando a lista, e segue se o canal aparecer.
export const useConectarPeloFacebook = ({
  foraDoAr = () => false,
  aoConectar,
  insistir = false,
}) => {
  const store = useStore();
  const { runEmbeddedSignup, reopenEmbeddedSignup } =
    useWhatsappEmbeddedSignup();

  // 'inicio' | 'janela' | 'conectando' | 'conferindo' | 'nao-confirmou' | 'fechou' | 'falhou' | 'nao-terminou' |
  // 'repetido' | 'sem-facebook' (a janela do Facebook não carregou nesta página)
  const estado = ref('inicio');
  const respostaDoFacebook = ref('');
  const numeroRepetido = ref('');

  const caixas = useMapGetter('inboxes/getInboxes');
  const idsDoOficial = () =>
    caixas.value
      .filter(caixa => caixa.channel_type === INBOX_TYPES.WHATSAPP)
      .map(caixa => caixa.id);

  // O número que já está num canal: se o canal é desta conta, dá para ir direto a ele.
  const canalDoNumero = computed(() => {
    const digitos = soDigitosDoTelefone(numeroRepetido.value);
    if (!digitos) return null;
    return (
      // Só o oficial: é ele que a Meta recusa repetir. O do celular com o mesmo número não é "este canal".
      caixas.value.find(
        caixa =>
          caixa.channel_type === INBOX_TYPES.WHATSAPP &&
          soDigitosDoTelefone(caixa.phone_number || '') === digitos
      ) || null
    );
  });

  // Carregar o Facebook antes do toque: com ele já na página, o navegador abre a janela sem tratar como propaganda.
  const prepararFacebook = async () => {
    try {
      await setupFacebookSdk(
        window.chatwootConfig?.whatsappAppId,
        window.chatwootConfig?.whatsappApiVersion
      );
      if (estado.value === 'sem-facebook') estado.value = 'inicio';
    } catch {
      estado.value = 'sem-facebook';
    }
  };
  // A lista de canais em dia antes do toque: é contra ela que a conferência acha o canal novo. Buscar depois do toque
  // atrasaria a janela, e o navegador a trataria como propaganda. Sem ela em dia, a conferência não adivinha.
  const listaEmDia = ref(false);
  onMounted(async () => {
    if (foraDoAr()) return;
    prepararFacebook();
    listaEmDia.value = !!(await store.dispatch('inboxes/get'));
  });

  // O Facebook não confirmou: pode ter dado certo do lado de lá. Confere a lista de canais por até um minuto e segue
  // sozinha se um WhatsApp oficial novo aparecer (`antes`: os que já existiam). Com o número do canal (`id`: criado, mas a
  // lista não veio), espera só ele aparecer na lista inteira.
  const UM_MINUTO = 60 * 1000;
  const A_CADA = 5 * 1000;
  let conferencia = null;
  // Cada conferência nova desfaz a anterior, inclusive a rodada que ainda espera a lista.
  let vez = 0;
  // Quem saiu da tela não é levado de volta por uma rodada que ainda estava esperando a lista.
  let naTela = true;
  const pararDeConferir = () => {
    vez += 1;
    clearTimeout(conferencia);
    conferencia = null;
  };
  const conferir = ({ antes = [], id = null, calada = false }) => {
    pararDeConferir();
    const minha = vez;
    if (!calada) estado.value = 'conferindo';
    const ate = Date.now() + UM_MINUTO;
    const rodada = async () => {
      // Sem a lista (a busca falhou), não procura: o que está guardado pode ser só o resumo do canal criado.
      const veio = await store.dispatch('inboxes/get');
      if (!naTela || minha !== vez) return;
      if (veio) listaEmDia.value = true;
      const oficiais = veio ? idsDoOficial() : [];
      const novo = id
        ? oficiais.find(cada => cada === id)
        : oficiais.find(cada => !antes.includes(cada));
      if (novo) {
        pararDeConferir();
        aoConectar(novo);
        return;
      }
      if (estado.value === 'conferindo' && Date.now() >= ate) {
        estado.value = 'nao-confirmou';
        if (!insistir) {
          pararDeConferir();
          return;
        }
      }
      conferencia = setTimeout(
        rodada,
        estado.value === 'conferindo' ? A_CADA : 2 * A_CADA
      );
    };
    rodada();
  };
  const { naoVeAJanela, abrirAJanelaDeNovo } = useJanelaEscondida(
    computed(() => estado.value === 'janela'),
    reopenEmbeddedSignup
  );

  onBeforeUnmount(() => {
    naTela = false;
    pararDeConferir();
  });

  // Sem `canal`, cria um. Com ele, termina o cadastro que a Meta ainda pede para esse número.
  const salvar = async (credenciais, canal) => {
    if (!canal)
      return store.dispatch(
        'inboxes/createWhatsAppEmbeddedSignup',
        credenciais
      );
    const { data } = await whatsappChannel.reauthorizeWhatsApp({
      inboxId: canal,
      ...credenciais,
    });
    if (!data?.success) throw new Error(data?.message || '');
    return { id: canal };
  };

  const conectar = async (canal = null) => {
    if (['janela', 'conectando', 'conferindo'].includes(estado.value)) return;
    pararDeConferir();
    respostaDoFacebook.value = '';
    estado.value = 'janela';
    // Sem a lista em dia, um canal que já existia pareceria novo: aí a conferência não acontece.
    const antes = listaEmDia.value ? idsDoOficial() : null;

    let credenciais;
    try {
      credenciais = await runEmbeddedSignup();
    } catch (erro) {
      if (erro?.code === SIGNUP_TIMEOUT_CODE) {
        if (antes && !canal) conferir({ antes });
        else estado.value = 'nao-confirmou';
        return;
      }
      respostaDoFacebook.value = erro?.message || '';
      estado.value = 'falhou';
      return;
    }
    // A pessoa fechou a janela, ou o navegador não deixou abrir.
    if (!credenciais) {
      estado.value = 'fechou';
      return;
    }

    estado.value = 'conectando';
    try {
      const criada = await salvar(credenciais, canal);
      // A resposta traz só o número do canal, e a próxima tela precisa dele inteiro: segue com a lista em dia. Se ela
      // não vier, a conferência busca de novo até achar o canal.
      const veio = criada?.id && (await store.dispatch('inboxes/get'));
      if (!naTela) return;
      if (veio) aoConectar(criada.id);
      else if (criada?.id) conferir({ id: criada.id });
      else if (antes) conferir({ antes });
      else estado.value = 'nao-confirmou';
    } catch (erro) {
      const dados = erro?.response?.data;
      if (dados?.code === 'phone_number_taken') {
        numeroRepetido.value = dados.phone_number || '';
        estado.value = 'repetido';
        return;
      }
      respostaDoFacebook.value =
        (erro?.response ? parseAPIErrorResponse(erro) : erro?.message) || '';
      estado.value = 'nao-terminou';
      // A criação pode ter passado do tempo da resposta e terminado depois.
      if (insistir && antes && !canal) conferir({ antes, calada: true });
    }
  };

  const recomecar = () => {
    estado.value = 'inicio';
  };

  return {
    estado,
    respostaDoFacebook,
    numeroRepetido,
    canalDoNumero,
    prepararFacebook,
    conectar,
    recomecar,
    naoVeAJanela,
    abrirAJanelaDeNovo,
  };
};
