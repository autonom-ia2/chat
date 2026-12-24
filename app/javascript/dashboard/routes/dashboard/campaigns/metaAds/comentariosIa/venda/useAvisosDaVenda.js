import { computed, ref } from 'vue';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { comPrazo } from '../comPrazo';
import {
  avisarNesteAparelho,
  navegadorPodeAvisar,
  noCelular,
} from './navegadorAvisa';

// Vender na conversa (#4010): onde a pessoa é avisada quando alguém quer comprar. A escolha é dela e vale para todos os posts.
export const AVISOS = ['wants', 'price', 'direct_stopped'];

export const useAvisosDaVenda = () => {
  // { wants, price, direct_stopped, phone, no_phone, whatsapp, device }, ou null enquanto não leu.
  const avisos = ref(null);
  const guardando = ref(false);
  const podeNoAparelho = ref(navegadorPodeAvisar());
  // Sem ninguém na conversa, o aviso vai para quem administra a conta: a tela só promete a essas pessoas.
  const { isAdmin } = useAdmin();

  const ler = async () => {
    try {
      const { data } = await comPrazo(VendasNoDirectAPI.getAvisos());
      avisos.value = data;
    } catch {
      // Sem a leitura, a tela não promete aviso nem pergunta por ele.
    }
  };

  // null quando valeu; senão, 'invalid_phone', 'company_number' ou 'rede'.
  const guardar = async mudancas => {
    guardando.value = true;
    try {
      const { data } = await comPrazo(VendasNoDirectAPI.saveAvisos(mudancas));
      avisos.value = data;
      return null;
    } catch (error) {
      const codigo = error?.response?.data?.error;
      return ['invalid_phone', 'company_number'].includes(codigo)
        ? codigo
        : 'rede';
    } finally {
      guardando.value = false;
    }
  };

  const noAparelho = async () => {
    guardando.value = true;
    const valeu = await avisarNesteAparelho();
    podeNoAparelho.value = navegadorPodeAvisar();
    if (valeu) avisos.value = { ...avisos.value, device: true };
    guardando.value = false;
    return valeu;
  };

  const ligados = computed(() => AVISOS.filter(aviso => avisos.value?.[aviso]));
  const temOnde = computed(() => {
    const { phone, whatsapp, device } = avisos.value || {};
    return Boolean(device || (phone && whatsapp));
  });
  // "Ana te avisa": o aviso de compra está ligado e tem por onde chegar a esta pessoa.
  const avisaCompra = computed(
    () => isAdmin.value && temOnde.value && Boolean(avisos.value?.wants)
  );
  const daParaEscolher = computed(
    () =>
      Boolean(avisos.value) && (avisos.value.whatsapp || podeNoAparelho.value)
  );
  // Falta dizer onde. Quem respondeu "Não tenho outro" não é perguntado de novo.
  const falta = computed(
    () =>
      isAdmin.value &&
      daParaEscolher.value &&
      Boolean(avisos.value.wants) &&
      !temOnde.value &&
      !avisos.value.no_phone
  );
  // O computador só avisa ligado, e o celular vai junto com a pessoa: lá, um toque; aqui, primeiro o WhatsApp.
  const celular = noCelular();
  const comecaPeloTelefone = computed(
    () => Boolean(avisos.value?.whatsapp) && !(celular && podeNoAparelho.value)
  );

  return {
    avisos,
    guardando,
    celular,
    podeNoAparelho,
    ligados,
    temOnde,
    avisaCompra,
    daParaEscolher,
    falta,
    comecaPeloTelefone,
    ler,
    guardar,
    noAparelho,
  };
};
