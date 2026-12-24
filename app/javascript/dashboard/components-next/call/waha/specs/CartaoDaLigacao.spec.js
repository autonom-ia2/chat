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

describe('CartaoDaLigacao: "Vou atender no celular" segura a agente (#3606, E1)', () => {
  it('com a agente, o toque pede para segurá-la e o cartão fica até o desfecho, com a saída de atender por aqui', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 2,
    });

    await botao(wrapper, "I'll answer on the phone").trigger('click');

    expect(wrapper.emitted('vouAtenderNoCelular')).toHaveLength(1);
    expect(botao(wrapper, 'Close')).toBeUndefined();
    await botao(wrapper, 'Answer right here').trigger('click');
    expect(wrapper.emitted('atender')).toHaveLength(1);
  });

  it('conta os segundos que faltam, e o leitor de tela ouve uma frase só', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 4,
      segundosDaAgente: 20,
    });
    await botao(wrapper, "I'll answer on the phone").trigger('click');
    await wrapper.setProps({ segundosDaAgente: 17 });

    expect(wrapper.text()).toContain(
      "If you don't answer within 17 seconds, Bia answers."
    );
    expect(wrapper.find('.sr-only').text()).toBe(
      "If you don't answer within 20 seconds, Bia answers."
    );
  });

  it('sem agente, não pede nada ao servidor e a saída de atender por aqui é o botão principal', async () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO });

    await botao(wrapper, "I'll answer on the phone").trigger('click');

    expect(wrapper.emitted('vouAtenderNoCelular')).toBeUndefined();
    expect(botao(wrapper, 'Close')).toBeUndefined();
    expect(botao(wrapper, 'Answer right here')).toBeDefined();
  });

  it('a agente não conseguiu enquanto a pessoa ia ao celular: o cartão diz que agora é com ela', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 2,
    });
    await botao(wrapper, "I'll answer on the phone").trigger('click');
    await wrapper.setProps({
      agente: '',
      toquesDaAgente: null,
      agenteFalhou: 'Bia',
    });

    expect(wrapper.text()).toContain("Bia couldn't answer");
  });

  it('com a agente já pegando, "Vou atender no celular" some', () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 0,
    });

    expect(botao(wrapper, "I'll answer on the phone")).toBeUndefined();
  });
});

describe('CartaoDaLigacao: o cliente já está com uma pessoa (#3606, C6)', () => {
  it('a colega vê de quem é o cliente e que pode atender', () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 4,
      dona: 'Marina',
    });

    expect(wrapper.text()).toContain("Marina's customer");
    expect(wrapper.text()).toContain(
      'You can answer. If no one answers within 4 rings, Bia answers.'
    );
  });

  it('a dona vê que o cliente é dela, e depois que a agente atende, que o resumo fica para ela', async () => {
    const wrapper = montar({
      estado: ESTADOS.TOCANDO,
      agente: 'Bia',
      toquesDaAgente: 4,
      dona: 'Marina',
      souDona: true,
    });
    expect(wrapper.text()).toContain('This is your customer');

    await wrapper.setProps({
      estado: ESTADOS.POR_COLEGA,
      colega: 'Bia',
      agenteIa: true,
    });
    expect(wrapper.text()).toContain(
      'When the call ends, the summary stays in the conversation for you.'
    );
  });
});

describe('CartaoDaLigacao: quem está ouvindo (#3890)', () => {
  it('quem atende vê quem ouve, no cartão aberto e na barra fina', async () => {
    const wrapper = montar({
      estado: ESTADOS.EM_LIGACAO,
      duracao: '04:18',
      ouvintes: ['Marina'],
    });
    expect(wrapper.text()).toContain('Marina is listening, without speaking.');

    await wrapper.setProps({ ouvintes: ['Marina', 'Pedro'] });
    expect(wrapper.text()).toContain(
      'Marina and Pedro are listening, without speaking.'
    );

    await wrapper.setProps({ pequeno: true });
    expect(wrapper.text()).toContain(
      'Marina and Pedro are listening, without speaking.'
    );
  });

  it('o último ouvinte sai: o leitor de tela ouve que ninguém mais está ouvindo', async () => {
    const wrapper = montar({
      estado: ESTADOS.EM_LIGACAO,
      duracao: '04:18',
      pequeno: true,
      ouvintes: ['Marina'],
    });
    const anuncio = () => wrapper.find('[aria-live="polite"]').text();
    expect(anuncio()).toBe('Marina is listening, without speaking.');

    await wrapper.setProps({ ouvintes: [] });
    expect(anuncio()).toBe('Nobody is listening anymore.');
  });

  it('sem ninguém ouvindo, nada muda', () => {
    const wrapper = montar({ estado: ESTADOS.EM_LIGACAO, duracao: '00:10' });
    expect(wrapper.text()).not.toContain('listening');
  });

  it('a ligação que toca para quem está ouvindo outra avisa que atender para a escuta', () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO, escutando: true });
    expect(wrapper.text()).toContain(
      'If you answer, listening stops by itself.'
    );
  });
});

describe('CartaoDaLigacao com uma gaveta ou janela aberta (#4168)', () => {
  it('tocando: só o que não tira a pessoa da tela', () => {
    const wrapper = montar({ estado: ESTADOS.TOCANDO, algoAberto: true });

    expect(botao(wrapper, 'Go to the conversation')).toBeUndefined();
    expect(botao(wrapper, 'Answer')).toBeDefined();
    expect(botao(wrapper, 'Decline')).toBeDefined();
  });

  it('perdida: fechar fica, e escrever para o cliente volta depois', async () => {
    const wrapper = montar({ estado: ESTADOS.PERDIDA, algoAberto: true });
    const quantos = wrapper.findAll('button').length;

    await wrapper.setProps({ algoAberto: false });
    expect(wrapper.findAll('button')).toHaveLength(quantos + 1);
  });

  it('não tira do campo quem está escrevendo; quem não está vai para Atender', async () => {
    const campo = document.createElement('textarea');
    document.body.append(campo);
    const tocar = async () => {
      const wrapper = mount(CartaoDaLigacao, {
        attachTo: document.body,
        props: { contato: { nome: 'Cliente' }, estado: ESTADOS.TOCANDO },
        global: {
          stubs: { Avatar: true, Icon: true, Spinner: true, NextButton: false },
        },
      });
      await wrapper.vm.$nextTick();
      const focado = document.activeElement;
      wrapper.unmount();
      return focado;
    };

    campo.focus();
    expect(await tocar()).toBe(campo);
    campo.blur();
    expect((await tocar()).textContent).toContain('Answer');
    campo.remove();
  });
});
