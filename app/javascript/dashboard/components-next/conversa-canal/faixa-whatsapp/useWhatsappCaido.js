// #3326 — as caixas cujo WhatsApp caiu, para o menu e para a lista geral. O servidor diz quais são em `waha_desconectada`
// (queda confirmada em duas conferências) e avisa o navegador quando muda.
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

// Nunca foi vista conectada desde que o registro existe: não há data de queda a mostrar, e nada a "re"conectar.
export const semDataDeQueda = caixa =>
  Boolean(caixa?.waha_desconectada && !caixa.waha_desconectada_desde);

// #3419: o servidor diz por que a caixa caiu (`waha_motivo`: `banned` ou `engine_issue`). O menu diz o motivo quando todas as
// caixas fora caíram pelo mesmo.
const ROTULOS = {
  banned: {
    menu: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.BLOQUEADO',
    botao: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.ABRIR_BLOQUEADO',
  },
  engine_issue: {
    menu: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.EM_CONSERTO',
    botao: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MENU.ABRIR_EM_CONSERTO',
    // Problema nosso: a pessoa não precisa fazer nada, o sinal vem em amarelo, como a faixa e o selo.
    calmo: true,
  },
  sem_data: {
    menu: 'CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO',
    botao: 'CONVERSA_CANAL.WHATSAPP_CAIU.ABRIR_MENU_SEM_DATA',
  },
  caiu: {
    menu: 'CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO',
    botao: 'CONVERSA_CANAL.WHATSAPP_CAIU.ABRIR_MENU_COM_AVISO',
  },
};

export const useWhatsappCaido = () => {
  const caixas = useMapGetter('inboxes/getInboxes');
  const fora = computed(() =>
    (caixas.value || []).filter(caixa => caixa.waha_desconectada)
  );

  const soSemData = computed(() => fora.value.every(semDataDeQueda));
  const motivos = computed(
    () => new Set(fora.value.map(caixa => caixa.waha_motivo || null))
  );
  const rotulos = computed(() => {
    const [unico] = motivos.value.size === 1 ? [...motivos.value] : [];
    if (ROTULOS[unico]) return ROTULOS[unico];
    return soSemData.value ? ROTULOS.sem_data : ROTULOS.caiu;
  });

  return {
    temCaixaFora: computed(() => fora.value.length > 0),
    soSemData,
    // As chaves de i18n do sinal: `menu` (texto e nome do ícone) e `botao` (botão do menu no celular).
    rotulos,
    // A lista geral só mostra queda com data: vermelho permanente ensina a ignorar a próxima.
    quedas: computed(() => fora.value.filter(caixa => !semDataDeQueda(caixa))),
  };
};
