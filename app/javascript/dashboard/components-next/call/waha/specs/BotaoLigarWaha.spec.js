// O botão "Ligar" só pergunta ao servidor quando a conta tem uma caixa que liga para o cliente: a WAHA comum, ou a
// oficial com o Híbrido e a flag da saída (#3748, `ligar_pelo_hibrido`).
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import BotaoLigarWaha from '../BotaoLigarWaha.vue';

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { destino: vi.fn() },
}));

withFullI18n();

const montar = caixas =>
  mount(BotaoLigarWaha, {
    props: { conversaId: 42, contato: { nome: 'Carlos Pereira' } },
    global: {
      plugins: [
        createStore({
          getters: {
            'inboxes/getInboxes': () => caixas,
            'inboxes/getInbox': () => id => caixas.find(c => c.id === id),
          },
        }),
      ],
      stubs: { NextButton: false },
    },
  });

describe('BotaoLigarWaha: em que conta o botão pergunta', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    LigacoesWahaAPI.destino.mockReset();
    LigacoesWahaAPI.destino.mockResolvedValue({
      data: { pode_ligar: true, conversation_id: 42, inbox_id: 7 },
    });
  });

  it('a conta só com a caixa híbrida que liga: pergunta e mostra o botão', async () => {
    const wrapper = montar([{ id: 7, name: 'Loja', ligar_pelo_hibrido: true }]);
    await flushPromises();

    expect(LigacoesWahaAPI.destino).toHaveBeenCalledWith({
      conversationId: 42,
      contactId: null,
    });
    expect(wrapper.find('[data-ligar="waha"]').exists()).toBe(true);
  });

  it('a caixa híbrida sem a flag da saída: nem pergunta, sem botão', async () => {
    const wrapper = montar([
      { id: 7, name: 'Loja', ligar_pelo_hibrido: false },
    ]);
    await flushPromises();

    expect(LigacoesWahaAPI.destino).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ligar="waha"]').exists()).toBe(false);
  });
});
