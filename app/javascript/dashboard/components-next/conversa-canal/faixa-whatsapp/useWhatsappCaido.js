// #3326 — as caixas cujo WhatsApp caiu, para o menu e para a lista geral. O servidor diz quais são em `waha_desconectada`
// (queda confirmada em duas conferências) e avisa o navegador quando muda.
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

// Nunca foi vista conectada desde que o registro existe: não há data de queda a mostrar, e nada a "re"conectar.
export const semDataDeQueda = caixa =>
  Boolean(caixa?.waha_desconectada && !caixa.waha_desconectada_desde);

export const useWhatsappCaido = () => {
  const caixas = useMapGetter('inboxes/getInboxes');
  const fora = computed(() =>
    (caixas.value || []).filter(caixa => caixa.waha_desconectada)
  );

  return {
    temCaixaFora: computed(() => fora.value.length > 0),
    soSemData: computed(() => fora.value.every(semDataDeQueda)),
    // A lista geral só mostra queda com data: vermelho permanente ensina a ignorar a próxima.
    quedas: computed(() => fora.value.filter(caixa => !semDataDeQueda(caixa))),
  };
};
