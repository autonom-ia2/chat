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
