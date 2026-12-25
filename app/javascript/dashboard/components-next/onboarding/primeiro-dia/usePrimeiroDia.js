import { computed, reactive, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { podePedirAvisos } from './useAvisos';

// #4087 (5.10) — quando a tela do primeiro dia aparece: só na entrada normal
// (Conversas, sem pedido no endereço: a conversa nova e os links com filtro
// abrem a mesma rota), para quem não administra a conta. Quem é gente nova e pode
// atender é o servidor que diz.
const FEITO = 'feito';
// Passou disso, ela vê Conversas, como sempre.
const PACIENCIA = 1500;
// Contas em que não há mais nada a mostrar até ela entrar de novo.
const dispensadas = new Set();

const naoDemora = pedido =>
  Promise.race([
    pedido.catch(() => null),
    new Promise(resolve => {
      setTimeout(resolve, PACIENCIA, null);
    }),
  ]);

export const usePrimeiroDia = () => {
  const route = useRoute();
  const { accountId, isCloudFeatureEnabled } = useAccount();
  const { isAdmin } = useAdmin();
  const { uiSettings, updateUISettings } = useUISettings();

  const dia = ref(null);
  const olhando = ref(false);
  let vez = 0;

  const jaViu = () => uiSettings.value?.primeiro_dia || {};
  const guardar = conta =>
    updateUISettings({ primeiro_dia: { ...jaViu(), [conta]: FEITO } });

  const naEntrada = computed(() =>
    route.name === 'home' &&
    !Object.keys(route.query || {}).length &&
    !isAdmin.value &&
    isCloudFeatureEnabled(FEATURE_FLAGS.PRIMEIROS_PASSOS_CONVERSADOS)
      ? accountId.value
      : null
  );

  // Já respondeu o primeiro cliente: a tela volta uma vez só, para oferecer os
  // avisos, e quando não há ninguém esperando.
  const mostra = ({ situacao, respondeu }) =>
    !respondeu || (situacao === 'em_dia' && podePedirAvisos());

  const decidir = (conta, achado) => {
    if (!achado) {
      dispensadas.add(conta);
      return;
    }
    const { situacao, respondeu, de_vez: deVez } = achado;
    if (situacao !== 'fora' && mostra(achado)) dia.value = achado;
    else dispensadas.add(conta);
    if (deVez || (respondeu && situacao === 'em_dia')) guardar(conta);
  };

  watch(
    naEntrada,
    async conta => {
      vez += 1;
      const minha = vez;
      dia.value = null;
      olhando.value = false;
      if (!conta || dispensadas.has(conta) || jaViu()[conta] === FEITO) return;
      olhando.value = true;
      const achado = await naoDemora(PrimeirosPassosAPI.colega());
      if (minha !== vez) return;
      olhando.value = false;
      decidir(conta, achado);
    },
    { immediate: true }
  );

  const depois = () => {
    dispensadas.add(accountId.value);
    dia.value = null;
  };
  const encerrar = () => {
    guardar(accountId.value);
    depois();
  };

  return reactive({ dia, olhando, encerrar, depois });
};
