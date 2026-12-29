import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import ContactAPI from 'dashboard/api/contacts';
import NomeDoContato from '../NomeDoContato.vue';
import { conferirNome, esquecerConferencia } from '../conferirNome';
import { criarI18n, criarStore } from './apoio';

// #4260 — o nome no painel: editar ali mesmo, "Usar este nome" e "Desfazer".
vi.mock('dashboard/api/contacts', () => ({
  default: {
    nomeNoWhatsapp: vi.fn(),
    usarNomeDoWhatsapp: vi.fn(),
    desfazerNomeDoWhatsapp: vi.fn(),
  },
}));

enableAutoUnmount(afterEach);

const TONHO = { id: 9, name: 'Loja do Tonho', phone_number: '+5511900000001' };
const resposta = (name, extra = {}) => ({
  data: {
    payload: { id: 9, name, additional_attributes: {} },
    sugestao: null,
    anterior: null,
    ...extra,
  },
});

const montar = async (props = {}, respostas = {}) => {
  const apoio = criarStore({ respostas });
  const wrapper = mount(NomeDoContato, {
    attachTo: document.body,
    props: {
      contact: TONHO,
      conversationId: 42,
      podeEditar: true,
      ...props,
    },
    global: { plugins: [apoio.store, criarI18n()] },
  });
  await flushPromises();
  return { wrapper, ...apoio };
};
const botao = (wrapper, texto) =>
  wrapper.findAll('button').find(b => b.text() === texto);
const gravacoes = acoes => acoes.filter(([nome]) => nome === 'contacts/update');

beforeEach(() => {
  vi.clearAllMocks();
  esquecerConferencia();
  ContactAPI.nomeNoWhatsapp.mockResolvedValue(resposta('Loja do Tonho'));
});

it('o contato que volta do servidor é outro objeto: não consulta de novo nem fecha a edição', async () => {
  const { wrapper } = await montar();
  await wrapper.find('[data-editar-nome]').trigger('click');

  await wrapper.setProps({ contact: { ...TONHO, email: 'a@example.com' } });
  await flushPromises();

  expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(1);
  expect(wrapper.find('input').exists()).toBe(true);
});

describe('sugestão do WhatsApp', () => {
  beforeEach(() => {
    ContactAPI.nomeNoWhatsapp.mockResolvedValue(
      resposta('Loja do Tonho', { sugestao: 'Marina Duarte' })
    );
  });

  it('um toque troca, e o "Desfazer" volta com o cartão', async () => {
    ContactAPI.usarNomeDoWhatsapp.mockResolvedValue(resposta('Marina Duarte'));
    const { wrapper, acoes } = await montar();
    expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledWith(9, 42);
    expect(wrapper.text()).toContain('Nome no WhatsApp');

    await botao(wrapper, 'Usar este nome').trigger('click');
    await flushPromises();
    expect(ContactAPI.usarNomeDoWhatsapp).toHaveBeenCalledWith(
      9,
      'Marina Duarte'
    );
    expect(wrapper.text()).toContain('Nome trocado');
    expect(document.activeElement.textContent).toContain('Desfazer');

    await botao(wrapper, 'Desfazer').trigger('click');
    await flushPromises();
    expect(gravacoes(acoes)).toEqual([
      ['contacts/update', { id: 9, name: 'Loja do Tonho' }],
    ]);
    expect(wrapper.text()).toContain('Usar este nome');
  });

  it('a conversa já conferiu ao abrir: o cartão entra pronto, sem outra consulta', async () => {
    await conferirNome(TONHO, 42);
    const { wrapper } = await montar();

    expect(botao(wrapper, 'Usar este nome').exists()).toBe(true);
    expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(1);
  });

  it('troca que chega durante a edição: quem cancela vê o nome de antes e o "Desfazer"', async () => {
    let responder;
    ContactAPI.nomeNoWhatsapp.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { wrapper } = await montar();
    await wrapper.find('[data-editar-nome]').trigger('click');
    responder(resposta('Marina Duarte', { anterior: 'Loja do Tonho' }));
    await flushPromises();
    // O topo da conversa põe o nome novo na tela.
    await wrapper.setProps({ contact: { ...TONHO, name: 'Marina Duarte' } });
    await botao(wrapper, 'Cancelar').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Antes: Loja do Tonho');
    expect(botao(wrapper, 'Desfazer').exists()).toBe(true);
    expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(1);
  });

  it('cancelar outra edição não tira o "Desfazer" do nome que a pessoa trocou', async () => {
    ContactAPI.usarNomeDoWhatsapp.mockResolvedValue(resposta('Marina Duarte'));
    const { wrapper } = await montar();
    await botao(wrapper, 'Usar este nome').trigger('click');
    await flushPromises();
    await wrapper.setProps({ contact: { ...TONHO, name: 'Marina Duarte' } });
    await wrapper.find('[data-editar-nome]').trigger('click');
    await botao(wrapper, 'Cancelar').trigger('click');
    await flushPromises();

    expect(botao(wrapper, 'Desfazer').exists()).toBe(true);
  });

  it('resposta atrasada durante a segunda edição: cancelar não tira o "Desfazer" do nome que a pessoa escreveu', async () => {
    let responder;
    ContactAPI.nomeNoWhatsapp.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { wrapper } = await montar();
    await wrapper.find('[data-editar-nome]').trigger('click');
    await wrapper.find('input').setValue('Marina');
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    await wrapper.setProps({ contact: { ...TONHO, name: 'Marina' } });
    ContactAPI.nomeNoWhatsapp.mockResolvedValue(resposta('Marina'));

    await wrapper.find('[data-editar-nome]').trigger('click');
    responder(resposta('Loja do Tonho'));
    await flushPromises();
    await botao(wrapper, 'Cancelar').trigger('click');
    await flushPromises();

    expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(2);
    expect(botao(wrapper, 'Desfazer').exists()).toBe(true);
  });

  it('outro atendente desfez: o nome trocado não reaparece', async () => {
    ContactAPI.nomeNoWhatsapp.mockResolvedValueOnce(
      resposta('Marina Duarte', { anterior: 'Loja do Tonho' })
    );
    const { wrapper, acoes } = await montar();
    await wrapper.setProps({ contact: { ...TONHO, name: 'Marina Duarte' } });
    ContactAPI.nomeNoWhatsapp.mockResolvedValue(resposta('Loja do Tonho'));
    await wrapper.setProps({ contact: { ...TONHO } });
    await flushPromises();

    expect(ContactAPI.nomeNoWhatsapp).toHaveBeenCalledTimes(2);
    expect(acoes.at(-1)[1].name).toBe('Loja do Tonho');
    expect(wrapper.text()).not.toContain('Marina Duarte');
  });

  it('cartão que chega atrasado: o toque que ia para outro botão não troca o nome', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    let responder;
    ContactAPI.nomeNoWhatsapp.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    ContactAPI.usarNomeDoWhatsapp.mockResolvedValue(resposta('Marina Duarte'));
    const { wrapper } = await montar();
    vi.advanceTimersByTime(2000);
    responder(resposta('Loja do Tonho', { sugestao: 'Marina Duarte' }));
    await flushPromises();

    await botao(wrapper, 'Usar este nome').trigger('click');
    expect(ContactAPI.usarNomeDoWhatsapp).not.toHaveBeenCalled();

    vi.advanceTimersByTime(600);
    await botao(wrapper, 'Usar este nome').trigger('click');
    expect(ContactAPI.usarNomeDoWhatsapp).toHaveBeenCalledTimes(1);
    vi.useRealTimers();
  });

  it('falhou: o cartão fica, com o que fazer', async () => {
    ContactAPI.usarNomeDoWhatsapp.mockRejectedValue(new Error('x'));
    const { wrapper } = await montar();

    await botao(wrapper, 'Usar este nome').trigger('click');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Não salvou. Tente de novo.'
    );
    expect(botao(wrapper, 'Usar este nome').exists()).toBe(true);
  });

  it('quem não pode editar vê só o nome e não consulta nada', async () => {
    const { wrapper } = await montar({ podeEditar: false });

    expect(wrapper.find('h2').text()).toBe('Loja do Tonho');
    expect(wrapper.text()).not.toContain('WhatsApp');
    expect(wrapper.find('button').exists()).toBe(false);
    expect(ContactAPI.nomeNoWhatsapp).not.toHaveBeenCalled();
  });
});

describe('troca que o servidor fez sozinho', () => {
  it('mostra o nome de antes; "Desfazer" pede ao servidor e, se falhar, continua à mão', async () => {
    ContactAPI.nomeNoWhatsapp.mockResolvedValue(
      resposta('Marina Duarte', { anterior: 'Loja do Tonho' })
    );
    ContactAPI.desfazerNomeDoWhatsapp
      .mockRejectedValueOnce(new Error('x'))
      .mockResolvedValue(resposta('Loja do Tonho'));
    const { wrapper, acoes } = await montar({
      contact: { ...TONHO, name: 'Marina Duarte' },
    });
    expect(wrapper.text()).toContain('Veio do WhatsApp');
    expect(wrapper.text()).toContain('Antes: Loja do Tonho');

    await botao(wrapper, 'Desfazer').trigger('click');
    await flushPromises();
    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Não desfez. Tente de novo.'
    );

    await botao(wrapper, 'Desfazer').trigger('click');
    await flushPromises();
    expect(gravacoes(acoes)).toEqual([]);
    expect(wrapper.text()).toContain('Usar este nome');
  });

  it('troca que chega atrasada: o toque que ia para outro botão não desfaz', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    let responder;
    ContactAPI.nomeNoWhatsapp.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    ContactAPI.desfazerNomeDoWhatsapp.mockResolvedValue(
      resposta('Loja do Tonho')
    );
    const { wrapper } = await montar();
    vi.advanceTimersByTime(2000);
    responder(resposta('Marina Duarte', { anterior: 'Loja do Tonho' }));
    await flushPromises();

    await botao(wrapper, 'Desfazer').trigger('click');
    expect(ContactAPI.desfazerNomeDoWhatsapp).not.toHaveBeenCalled();

    vi.advanceTimersByTime(600);
    await botao(wrapper, 'Desfazer').trigger('click');
    expect(ContactAPI.desfazerNomeDoWhatsapp).toHaveBeenCalledTimes(1);
    vi.useRealTimers();
  });

  it('sem resposta do servidor, nenhum erro na tela', async () => {
    ContactAPI.nomeNoWhatsapp.mockRejectedValue(new Error('x'));
    const { wrapper } = await montar();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.find('h2').text()).toBe('Loja do Tonho');
    expect(wrapper.text()).not.toContain('WhatsApp');
  });
});

describe('editar no lugar', () => {
  const abrir = async (props, respostas) => {
    const apoio = await montar(props, respostas);
    await apoio.wrapper.find('[data-editar-nome]').trigger('click');
    await flushPromises();
    return apoio;
  };

  it('abre com o nome selecionado, Enter salva e o foco volta ao lápis', async () => {
    const { wrapper, acoes } = await abrir();
    const campo = wrapper.find('input').element;
    expect(document.activeElement).toBe(campo);
    expect([campo.selectionStart, campo.selectionEnd]).toEqual([0, 13]);

    await wrapper.find('input').setValue('  Marina ');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(gravacoes(acoes)).toEqual([
      ['contacts/update', { id: 9, name: 'Marina' }],
    ]);
    expect(wrapper.text()).toContain('Nome trocado');
    expect(document.activeElement).toBe(
      wrapper.find('[data-editar-nome]').element
    );
  });

  it('Esc cancela sem gravar, e o campo vazio não salva', async () => {
    const { wrapper, acoes } = await abrir();
    await wrapper.find('input').setValue('   ');
    expect(botao(wrapper, 'Salvar').element.disabled).toBe(true);

    await wrapper.find('input').trigger('keydown', { key: 'Escape' });
    await flushPromises();

    expect(wrapper.find('form').exists()).toBe(false);
    expect(gravacoes(acoes)).toEqual([]);
    expect(document.activeElement).toBe(
      wrapper.find('[data-editar-nome]').element
    );
  });

  it('falhou: o texto fica no campo, ligado ao erro', async () => {
    const { wrapper } = await abrir(
      {},
      { 'contacts/update': () => Promise.reject(new Error('x')) }
    );
    await wrapper.find('input').setValue('Marina');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    const campo = wrapper.find('input');
    expect(campo.element.value).toBe('Marina');
    expect(campo.attributes('aria-describedby')).toBe(
      wrapper.find('[role="alert"]').attributes('id')
    );
  });

  it('trocou de conversa editando: fecha e nunca grava no contato seguinte', async () => {
    const { wrapper, acoes } = await abrir();
    await wrapper.find('input').setValue('Marina');
    await wrapper.setProps({
      contact: { id: 10, name: 'Rui' },
      conversationId: 43,
    });
    await flushPromises();

    expect(wrapper.find('form').exists()).toBe(false);
    expect(gravacoes(acoes)).toEqual([]);
  });

  it('trocou de conversa enquanto salvava: a resposta não mexe na tela do seguinte', async () => {
    let terminar;
    const { wrapper } = await abrir(
      {},
      {
        'contacts/update': () =>
          new Promise(resolve => {
            terminar = resolve;
          }),
      }
    );
    await wrapper.find('input').setValue('Marina');
    await wrapper.find('form').trigger('submit');
    await wrapper.setProps({
      contact: { id: 10, name: 'Rui' },
      conversationId: 43,
    });
    terminar();
    await flushPromises();

    expect(wrapper.text()).not.toContain('Nome trocado');
  });
});
