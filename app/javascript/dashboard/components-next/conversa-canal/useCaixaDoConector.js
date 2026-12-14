// A caixa de uma mensagem, pelo inbox_id dela, é uma caixa WAHA? Ver caixaDoConector. Vale
// para o balão, a citada e a busca, que pode trazer mensagens de várias caixas.
import { useMapGetter } from 'dashboard/composables/store';
import { caixaDoConector } from './pele';

export const useCaixaDoConector = () => {
  const caixaPorId = useMapGetter('inboxes/getInbox');
  return inboxId =>
    Boolean(inboxId) && caixaDoConector(caixaPorId.value(inboxId));
};
