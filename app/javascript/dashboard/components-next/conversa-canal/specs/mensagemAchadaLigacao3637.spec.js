import { createStore } from 'vuex';
import { mount, enableAutoUnmount } from '@vue/test-utils';
import conversaCanalPtBR from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import MensagemAchada from '../busca/MensagemAchada.vue';
import { criarI18n } from '../../Conversation/ListaDeConversas/specs/apoio';

// #3637 — a lupa acha a ligação pelo que se falou nela: o resultado diz "Ligação:", com o ícone do telefone e o
// trecho falado com a palavra marcada. Mensagem sem ligação: como antes.
vi.mock('dashboard/components-next/conversa-canal/nomeNoGrupo', () => ({
  useTextoDoGrupo: () => mensagem => mensagem.content || '',
}));

enableAutoUnmount(afterEach);

const store = createStore({
  getters: {
    getCurrentUser: () => ({ id: 1 }),
    getCurrentAccountId: () => 1,
    'accounts/getAccount': () => () => ({ id: 1 }),
  },
});
const global = { plugins: [criarI18n(conversaCanalPtBR), store] };

const montar = (mensagem, busca) =>
  mount(MensagemAchada, {
    props: {
      mensagem: { id: 7, created_at: 1765371600, ...mensagem },
      busca,
      nomeDoContato: 'Carla',
    },
    global,
  });

describe('MensagemAchada na ligação', () => {
  it('achada no que se falou: "Ligação:", o telefone e o trecho marcado', () => {
    const wrapper = montar(
      {
        message_type: 2,
        content: 'Ligação atendida por Marina',
        texto_da_ligacao: 'Quero cotar o seguro · Mando a proposta amanhã',
      },
      'proposta'
    );

    expect(wrapper.text()).toContain('Ligação:');
    expect(wrapper.text()).toContain('Mando a proposta amanhã');
    expect(wrapper.find('.i-lucide-phone').exists()).toBe(true);
    expect(wrapper.find('.i-lucide-mic').exists()).toBe(false);
    expect(wrapper.find('mark').text()).toBe('proposta');
    expect(wrapper.attributes('aria-label')).toContain('Ligação');
  });

  it('mensagem com áudio continua "Áudio:", com o microfone', () => {
    const wrapper = montar(
      { message_type: 0, content: '', transcribed_text: 'Meu boleto venceu' },
      'boleto'
    );

    expect(wrapper.text()).toContain('Áudio:');
    expect(wrapper.find('.i-lucide-mic').exists()).toBe(true);
    expect(wrapper.find('.i-lucide-phone').exists()).toBe(false);
  });

  it('mensagem escrita: sem rótulo de ligação nem de áudio', () => {
    const wrapper = montar(
      { message_type: 0, content: 'O boleto chegou', texto_da_ligacao: null },
      'boleto'
    );

    expect(wrapper.text()).not.toContain('Ligação');
    expect(wrapper.text()).not.toContain('Áudio');
    expect(wrapper.find('mark').text()).toBe('boleto');
  });
});
