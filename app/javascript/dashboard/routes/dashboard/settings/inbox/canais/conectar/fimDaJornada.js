// Onde a jornada de conectar termina: nas conversas do canal ou, para quem saiu dos Primeiros passos com o Guia (#4087)
// para preencher os dados da Meta ou da Twilio, de volta ao Guia.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { ehDoOficial } from './jornada';

// Fica na sessão da aba, por algumas horas: ela sai para copiar os dados em outro site, e o celular pode recarregar a
// página na volta.
const CHAVE = 'primeirosPassos:voltaAoGuia';
const VALE_POR = 3 * 60 * 60 * 1000;

export const guardarVoltaAoGuia = conta => {
  try {
    window.sessionStorage.setItem(
      CHAVE,
      JSON.stringify({ conta: Number(conta), em: Date.now() })
    );
  } catch {
    // Aba sem armazenamento: o fim da jornada fica com os botões de sempre.
  }
};

export const esquecerVoltaAoGuia = () => {
  try {
    window.sessionStorage.removeItem(CHAVE);
  } catch {
    // Aba sem armazenamento: não há volta guardada.
  }
};

// O canal desta conta está sendo conectado a pedido do Guia?
export const veioDoGuia = conta => {
  try {
    const volta = JSON.parse(window.sessionStorage.getItem(CHAVE) || 'null');
    return volta?.conta === Number(conta) && Date.now() - volta.em < VALE_POR;
  } catch {
    return false;
  }
};

// `canal`: o que acabou de conectar. `conversas` e `rotulo`: o fim de sempre, as conversas do canal.
// Quem desistiu do oficial e conectou outra coisa (o e-mail, o site) segue para as conversas dela.
export const useFimDaJornada = ({ canal, conversas, rotulo }) => {
  const { t } = useI18n();
  const route = useRoute();
  const veio = veioDoGuia(route.params.accountId);
  const comOGuia = computed(() => veio && ehDoOficial(canal()));
  return {
    comOGuia,
    destino: computed(() =>
      comOGuia.value
        ? {
            name: 'first_steps',
            params: { accountId: route.params.accountId },
          }
        : conversas()
    ),
    rotulo: computed(() =>
      comOGuia.value
        ? t('ONBOARDING_TRAIL.COM_GUIA.CONECTAR.CONTINUAR_COM_O_GUIA')
        : rotulo()
    ),
  };
};
