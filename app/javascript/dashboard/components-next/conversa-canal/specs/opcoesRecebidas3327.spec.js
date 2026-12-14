import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import { defineComponent, h, ref } from 'vue';
import en from 'dashboard/i18n/locale/en/conversaCanal.json';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import { provideMessageContext } from '../../message/provider.js';
import { fornecerConversaDaTela } from '../conversaDaTela';
import { textoDaMensagem } from '../ecoDoCelular';
import { ESCREVER_OPCAO, opcaoPorEscrever } from '../opcaoNaResposta';
import OpcoesRecebidas from '../OpcoesRecebidas.vue';

// #3327: a lista e os botões que outra empresa manda. O toque prepara a resposta e não envia.
const opcoes = titulos => titulos.map(title => ({ id: `id_${title}`, title }));
const LISTA = {
  kind: 'list',
  button: 'Ver assuntos',
  text: 'Como podemos ajudar?',
  sections: [
    {
      title: 'Compra',
      options: [{ id: 'a', title: 'Trocar', description: 'Até 30 dias' }],
    },
    { title: 'Outros', options: opcoes(['Falar com uma pessoa']) },
  ],
};
const botoes = titulos => ({
  kind: 'buttons',
  text: 'Podemos manter?',
  sections: [{ options: opcoes(titulos) }],
});

const ATENDENDO = { id: 77, status: 'open', meta: {} };
const montar = (
  recebidas,
  { conversa = ATENDENDO, podeAtender = true, soLeitura = false } = {}
) => {
  document.body.innerHTML =
    '<div><div class="conversation-panel"><div id="lugar"></div></div></div>';
  return mount(
    defineComponent({
      setup() {
        if (soLeitura)
          fornecerConversaDaTela({ conversa: ref(conversa), anexos: ref([]) });
        provideMessageContext({
          id: ref(2),
          conversationId: ref(77),
          contentAttributes: ref(
            recebidas ? { receivedOptions: recebidas } : {}
          ),
        });
        return () => h(OpcoesRecebidas);
      },
    }),
    {
      attachTo: '#lugar',
      global: {
        plugins: [
          createStore({
            getters: {
              getSelectedChat: () => conversa,
              canOperateConversation: () => () => podeAtender,
            },
          }),
          createI18n({
            legacy: false,
            locale: 'en',
            messages: { en },
            missingWarn: false,
            fallbackWarn: false,
          }),
        ],
      },
    }
  );
};
const naTela = seletor => [...document.querySelectorAll(seletor)];

describe('opções recebidas na conversa (#3327)', () => {
  const eventos = [];
  const ouvir = (tipo, valor) => eventos.push([tipo, valor]);
  beforeEach(() => {
    eventos.length = 0;
    localStorage.clear();
    emitter.on('*', ouvir);
  });
  afterEach(() => {
    emitter.off('*', ouvir);
    document.body.innerHTML = '';
  });

  it('sem a chave, nada aparece', () => {
    montar(null);
    expect(naTela('[data-opcoes-recebidas]')).toHaveLength(0);
  });

  it('a lista abre a janela com seções, descrições e o aviso, sem rádio', async () => {
    const tela = montar(LISTA);
    const ver = tela.find('[data-ver-opcoes-recebidas]');
    expect(ver.text()).toBe('Ver assuntos');
    await ver.trigger('click');

    const janela = naTela('[data-janela-da-lista]')[0];
    expect(janela.textContent).toContain('Compra');
    expect(janela.textContent).toContain('Até 30 dias');
    expect(naTela('[data-aviso-da-lista]')[0].textContent).toContain(
      'check and send'
    );
    expect(naTela('[data-option-row] button')).toHaveLength(2);
    expect(naTela('[data-option-row] .rounded-full')).toHaveLength(0);
  });

  it('tocar na opção cita a mensagem e escreve o título, e nada é enviado', async () => {
    const tela = montar(LISTA);
    await tela.find('[data-ver-opcoes-recebidas]').trigger('click');
    naTela('[data-option-row] button')[0].click();
    await vi.waitFor(() => expect(eventos).toHaveLength(2));

    expect(eventos.map(([tipo]) => tipo)).toEqual([
      BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE,
      ESCREVER_OPCAO,
    ]);
    expect(eventos[0][1]).toEqual({ responder: true });
    expect(opcaoPorEscrever(77)).toEqual({
      conversa: 77,
      mensagem: 2,
      titulo: 'Trocar',
    });
    expect(
      Object.values(JSON.parse(Object.values({ ...localStorage })[0]))
    ).toEqual([2]);
    expect(naTela('[data-janela-da-lista]')).toHaveLength(0);
  });

  it('até três botões ficam no balão; com mais, dois e "Ver todas as opções"', () => {
    montar(botoes(['A', 'B', 'C']));
    expect(naTela('[data-opcao-recebida]')).toHaveLength(3);
    expect(naTela('[data-ver-opcoes-recebidas]')).toHaveLength(0);

    montar(botoes(['A', 'B', 'C', 'D']));
    expect(naTela('[data-opcao-recebida]')).toHaveLength(2);
    expect(naTela('[data-ver-opcoes-recebidas]')).toHaveLength(1);
  });

  it.each([
    ['quem só lê a conversa', { soLeitura: true }, 'cannot reply'],
    ['quem não pode atender', { podeAtender: false }, 'cannot reply'],
    [
      'conversa com o robô',
      {
        conversa: {
          id: 77,
          status: 'pending',
          meta: { assignee_type: 'AgentBot' },
        },
      },
      'tap Take over',
    ],
  ])('%s vê as opções, sem tocar', async (_, opcao, aviso) => {
    montar(botoes(['A', 'B']), opcao);
    expect(naTela('button[data-opcao-recebida]')).toHaveLength(0);
    expect(naTela('[data-opcao-recebida]')).toHaveLength(2);

    const tela = montar(LISTA, opcao);
    await tela.find('[data-ver-opcoes-recebidas]').trigger('click');
    expect(naTela('[data-option-row] button')).toHaveLength(0);
    expect(naTela('[data-aviso-da-lista]')[0].textContent).toContain(aviso);
  });

  it('balão, citação e prévia mostram o texto que chegou; editada, o texto novo', () => {
    const content = 'Como podemos ajudar?\n\nOpções:\n- Trocar';
    expect(textoDaMensagem(content, { received_options: LISTA })).toBe(
      LISTA.text
    );
    expect(textoDaMensagem(content, { receivedOptions: LISTA })).toBe(
      LISTA.text
    );
    expect(
      textoDaMensagem('Novo', { received_options: LISTA, edited_at: 1 })
    ).toBe('Novo');
    expect(textoDaMensagem(content, {})).toBe(content);
    expect(
      textoDaMensagem('Opções:\n- Sim', {
        received_options: { ...LISTA, text: '' },
      })
    ).toBe('');
  });
});
