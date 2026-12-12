import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AcoesDaSaida from '../AcoesDaSaida.vue';
import { ESTADOS } from '../estados';

withFullI18n();

const montar = (estado, saida = {}) =>
  mount(AcoesDaSaida, {
    props: { estado, saida },
    global: { stubs: { NextButton: false } },
  });

const rotulos = wrapper => wrapper.findAll('button').map(b => b.text());
const clicar = async (wrapper, texto) => {
  await wrapper
    .findAll('button')
    .find(b => b.text() === texto)
    .trigger('click');
  return wrapper.emitted('acao').at(-1)[0];
};

describe('AcoesDaSaida: nenhum beco sem saída (#3509)', () => {
  it('caixa desconectada, quem reconecta: Reconectar a caixa', async () => {
    const wrapper = montar(ESTADOS.CAIXA_DESCONECTADA, {
      podeReconectar: true,
    });

    expect(rotulos(wrapper)).toEqual(['Reconnect the inbox', 'Close']);
    expect(await clicar(wrapper, 'Reconnect the inbox')).toBe(
      'reconectarCaixa'
    );
  });

  it('caixa desconectada, quem não reconecta: Tentar de novo depois que a caixa voltar', async () => {
    const wrapper = montar(ESTADOS.CAIXA_DESCONECTADA, {
      podeReconectar: false,
    });

    expect(rotulos(wrapper)).toEqual(['Try again', 'Close']);
    expect(await clicar(wrapper, 'Try again')).toBe('ligarDeNovo');
  });

  it('Híbrido desconectado, quem reconecta: Reconectar a caixa e, como a mensagem sai, Mandar mensagem (#3748)', async () => {
    const wrapper = montar(ESTADOS.CAIXA_DESCONECTADA, {
      podeReconectar: true,
      mensagemSai: true,
    });

    expect(rotulos(wrapper)).toEqual([
      'Reconnect the inbox',
      'Send a message',
      'Close',
    ]);
    expect(await clicar(wrapper, 'Send a message')).toBe('escrever');
  });

  it('Híbrido desconectado, quem não reconecta: Mandar mensagem primeiro (#3748)', async () => {
    const wrapper = montar(ESTADOS.CAIXA_DESCONECTADA, {
      podeReconectar: false,
      mensagemSai: true,
    });

    expect(rotulos(wrapper)).toEqual(['Send a message', 'Close']);
    expect(await clicar(wrapper, 'Send a message')).toBe('escrever');
  });

  it('Híbrido desconectado com a janela de 24 horas fechada: sem Mandar mensagem, como a caixa WAHA (#3748)', () => {
    expect(
      rotulos(
        montar(ESTADOS.CAIXA_DESCONECTADA, {
          podeReconectar: false,
          hibrido: true,
          mensagemSai: false,
        })
      )
    ).toEqual(['Try again', 'Close']);
  });

  it('Híbrido desconectado, janela fechada, com modelo: quem reconecta tem Reconectar e Escolher modelo (#3748)', async () => {
    const wrapper = montar(ESTADOS.CAIXA_DESCONECTADA, {
      podeReconectar: true,
      hibrido: true,
      mensagemSai: false,
      temModelo: true,
    });

    expect(rotulos(wrapper)).toEqual([
      'Reconnect the inbox',
      'Choose a template',
      'Close',
    ]);
    expect(await clicar(wrapper, 'Choose a template')).toBe('escolherModelo');
  });

  it('Híbrido desconectado, janela fechada, com modelo: quem não reconecta tem Escolher modelo primeiro (#3748)', () => {
    expect(
      rotulos(
        montar(ESTADOS.CAIXA_DESCONECTADA, {
          podeReconectar: false,
          hibrido: true,
          mensagemSai: false,
          temModelo: true,
        })
      )
    ).toEqual(['Choose a template', 'Try again', 'Close']);
  });

  it('sem WhatsApp na caixa com o Híbrido: falar com o cliente primeiro, depois conferir o número (#3748)', async () => {
    const aberta = montar(ESTADOS.SEM_WHATSAPP, {
      hibrido: true,
      mensagemSai: true,
    });
    expect(rotulos(aberta)).toEqual([
      'Send a message',
      'Check the number',
      'Close',
    ]);
    expect(await clicar(aberta, 'Send a message')).toBe('escrever');

    const fechada = montar(ESTADOS.SEM_WHATSAPP, {
      hibrido: true,
      mensagemSai: false,
      temModelo: true,
    });
    expect(rotulos(fechada)).toEqual([
      'Choose a template',
      'Check the number',
      'Close',
    ]);
    expect(await clicar(fechada, 'Choose a template')).toBe('escolherModelo');
  });

  it('sem WhatsApp: só Conferir o número, que leva ao contato (nada de outro canal)', () => {
    expect(rotulos(montar(ESTADOS.SEM_WHATSAPP))).toEqual([
      'Check the number',
      'Close',
    ]);
  });

  it('já em ligação em outra aba, em curso: Abrir a ligação', async () => {
    const wrapper = montar(ESTADOS.JA_EM_LIGACAO, {
      outra: { id: 77, status: 'in-progress' },
    });

    expect(rotulos(wrapper)).toEqual(['Open the call', 'Close']);
    expect(await clicar(wrapper, 'Open the call')).toBe('abrirAOutra');
  });

  it('já em ligação em outra aba, ainda chamando (ou sem saber qual): Tentar de novo', async () => {
    expect(
      rotulos(
        montar(ESTADOS.JA_EM_LIGACAO, { outra: { id: 77, status: 'ringing' } })
      )
    ).toEqual(['Try again', 'Close']);
    expect(rotulos(montar(ESTADOS.JA_EM_LIGACAO, { outra: null }))).toEqual([
      'Try again',
      'Close',
    ]);
  });
});
