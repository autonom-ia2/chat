import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CartaoDaLigacao from '../CartaoDaLigacao.vue';
import { ESTADOS } from '../estados';

withFullI18n();

const montar = props =>
  mount(CartaoDaLigacao, {
    props: {
      contato: { nome: 'Cliente', telefone: '' },
      conversaId: 42,
      ...props,
    },
    // O setup troca o NextButton por um <button> vazio; aqui vale o botão de verdade, com o rótulo.
    global: {
      stubs: { Avatar: true, Icon: true, Spinner: true, NextButton: false },
    },
  });

const botao = (wrapper, texto) =>
  wrapper.findAll('button').find(b => b.text() === texto);

describe('CartaoDaLigacao: rodapé', () => {
  it('na conversa de quem liga, tocando: Recusar aparece e pede confirmação; Ir para a conversa some', async () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO, naConversa: true });

    expect(botao(wrapper, 'Go to the conversation')).toBeUndefined();
    const recusar = botao(wrapper, 'Decline');
    expect(recusar).toBeDefined();

    await recusar.trigger('click');

    expect(wrapper.emitted('recusar')).toBeUndefined();
    await botao(wrapper, 'Yes, decline').trigger('click');
    expect(wrapper.emitted('recusar')).toHaveLength(1);
  });

  it('na conversa de quem liga, em ligação: Diminuir aparece', async () => {
    const wrapper = montar({
      estado: ESTADOS.EM_LIGACAO,
      naConversa: true,
      duracao: '00:10',
    });

    expect(botao(wrapper, 'Go to the conversation')).toBeUndefined();
    await botao(wrapper, 'Minimize').trigger('click');
    expect(wrapper.emitted('diminuir')).toHaveLength(1);
  });

  it('a agente de IA não conseguiu atender: a pessoa ainda pode recusar (#3530)', () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      naConversa: true,
      agenteFalhou: 'Bia',
    });

    expect(botao(wrapper, 'Decline')).toBeDefined();
  });

  it('fora da conversa, tocando: Ir para a conversa e Recusar', () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO });

    expect(botao(wrapper, 'Go to the conversation')).toBeDefined();
    expect(botao(wrapper, 'Decline')).toBeDefined();
  });

  it('indo atender no celular: sem rodapé', async () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO, naConversa: true });

    await botao(wrapper, "I'll answer on the phone").trigger('click');

    expect(botao(wrapper, 'Decline')).toBeUndefined();
  });
});

describe('CartaoDaLigacao: a agente de IA (#3530)', () => {
  it('colega recebendo a passagem, com a agente marcada: sem "Passar para Bia" nem Recusar, com "Agora não" (#3530 + #3512)', () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      passadaPor: 'Ana',
      agente: 'Bia',
      toquesDaAgente: 3,
    });

    expect(wrapper.find('[data-deixar-com-agente]').exists()).toBe(false);
    expect(botao(wrapper, 'Decline')).toBeUndefined();
    expect(botao(wrapper, 'Not now')).toBeDefined();
  });

  it('tocando com a agente marcada: o botão é "Passar para Bia"', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 3,
    });

    await botao(wrapper, 'Hand over to Bia').trigger('click');
    expect(wrapper.emitted('deixarComAgente')).toHaveLength(1);
  });

  it('na conversa, tocando: deitado, com o selo na linha de quem liga e os botões lado a lado', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      caixa: 'WhatsApp Vendas Centro',
      agente: 'Bia',
      toquesDaAgente: 4,
      naConversa: true,
    });

    expect(wrapper.find('[data-deitado]').exists()).toBe(true);
    // Sem o cabeçalho do canal e sem o texto do celular: a conversa já diz de onde é.
    expect(wrapper.text()).not.toContain('WhatsApp Vendas Centro');
    expect(wrapper.text()).toContain('Ringing');
    const linha = botao(wrapper, 'Answer').element.parentElement;
    expect(linha.className).not.toContain('flex-col');
    await botao(wrapper, 'Hand over to Bia').trigger('click');
    expect(wrapper.emitted('deixarComAgente')).toHaveLength(1);
  });

  it('fora da conversa, tocando: o cartão de sempre, em pé', () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO, naConversa: false });

    expect(wrapper.find('[data-deitado]').exists()).toBe(false);
  });

  it('a agente atendeu e a pessoa está fora da conversa: o cartão inteiro, com Acompanhar na conversa', () => {
    const wrapper = montar({
      estado: ESTADOS.POR_COLEGA,
      agenteIa: true,
      colega: 'Bia',
      naConversa: false,
    });

    expect(wrapper.find('[data-acompanhar-na-conversa]').exists()).toBe(true);
  });

  it('o cabeçalho diz só o canal, sem "Ligação de voz ·"', () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      caixa: 'WhatsApp Vendas Centro',
    });

    expect(wrapper.text()).toContain('WhatsApp Vendas Centro');
    expect(wrapper.text()).not.toContain('Voice call ·');
  });
});
