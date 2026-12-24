import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises } from '@vue/test-utils';
import {
  criarConversaPorVoz,
  emPedacos,
  FASES,
  MAX_POR_VEZ,
  SILENCIO_COM_PASSO_MS,
  SILENCIO_NO_TRABALHO_MS,
} from '../conversaPorVoz';

const ouviu = delta => ({ type: 'session.input_transcript.delta', delta });
const delegou = id => ({
  type: 'session.delegation.created',
  delegation: { id },
});

describe('conversaPorVoz', () => {
  let enviar;
  let perguntar;
  let relogio;
  let conversa;
  let resolver;

  beforeEach(() => {
    enviar = vi.fn();
    relogio = 0;
    perguntar = vi.fn(
      () =>
        new Promise((ok, falha) => {
          resolver = { ok, falha };
        })
    );
    conversa = criarConversaPorVoz({ enviar, perguntar, agora: () => relogio });
    conversa.receber({ type: 'session.started' });
  });

  it('manda ao Guia o que a pessoa falou e devolve a resposta para a voz', async () => {
    conversa.receber(ouviu('Cria um funil '));
    conversa.receber(ouviu('de consórcio.'));
    const trabalho = conversa.receber(delegou('d1'));

    expect(perguntar.mock.calls[0][0]).toBe('Cria um funil de consórcio.');
    expect(conversa.estado.fase).toBe(FASES.FAZENDO);
    resolver.ok('Pronto, criei o funil.');
    await trabalho;

    expect(enviar).toHaveBeenCalledWith({
      type: 'session.commentary.append',
      delegation_id: 'd1',
      content: 'Pronto, criei o funil.',
    });
    expect(conversa.estado.fase).toBe(FASES.OUVINDO);
  });

  it('não repete no segundo pedido o que já foi pedido no primeiro', () => {
    conversa.receber(ouviu('Cria um funil.'));
    conversa.receber(delegou('d1'));
    conversa.receber(ouviu('Troca Pago por Contemplado.'));
    conversa.receber(delegou('d2'));

    expect(perguntar.mock.calls[1][0]).toBe('Troca Pago por Contemplado.');
  });

  it('faz o pedido uma vez só quando a mesma delegação chega de novo', () => {
    conversa.receber(ouviu('Cria um funil.'));
    conversa.receber(delegou('d1'));
    conversa.receber(ouviu('Isso.'));
    conversa.receber(delegou('d1'));

    expect(perguntar).toHaveBeenCalledTimes(1);
  });

  it('fica calado quando a mensagem entrou no trabalho em curso', async () => {
    conversa.receber(ouviu('E muda o nome.'));
    const trabalho = conversa.receber(delegou('d1'));
    resolver.ok(null);
    await trabalho;

    expect(enviar).not.toHaveBeenCalled();
  });

  it('diz que não deu quando o Guia falha, sem parar a conversa', async () => {
    conversa.receber(ouviu('Cria um funil.'));
    const trabalho = conversa.receber(delegou('d1'));
    resolver.falha(new Error('rede'));
    await trabalho;

    expect(enviar.mock.calls[0][0].content).toContain('Não deu para concluir');
    expect(conversa.estado.fase).toBe(FASES.OUVINDO);
  });

  it('avisa que continua só quando o trabalho passa do silêncio combinado', () => {
    conversa.receber(ouviu('Cria um funil.'));
    conversa.receber(delegou('d1'));
    relogio = SILENCIO_NO_TRABALHO_MS - 1;
    conversa.lembrar();
    expect(enviar).not.toHaveBeenCalled();

    relogio = SILENCIO_NO_TRABALHO_MS;
    conversa.lembrar();
    conversa.lembrar();
    expect(enviar).toHaveBeenCalledTimes(1);
    expect(enviar.mock.calls[0][0].type).toBe('session.instructions.append');
  });

  describe('com a resposta chegando aos poucos', () => {
    const TEXTO = 'O funil Consórcio está criado. Ele tem quatro etapas. Quer';
    const ditos = () => enviar.mock.calls.map(([evento]) => evento.content);
    const andar = (dados, n = 0) => perguntar.mock.calls[n][1](dados);

    beforeEach(() => {
      conversa.receber(ouviu('Cria um funil.'));
      conversa.receber(delegou('d1'));
    });

    it('conta o passo novo antes, e sem esperar o silêncio inteiro', () => {
      andar({ frase: 'Lendo os funis…', texto: '' });
      relogio = SILENCIO_COM_PASSO_MS;
      conversa.lembrar();
      expect(ditos()).toEqual([expect.stringContaining('Lendo os funis…')]);

      relogio += SILENCIO_COM_PASSO_MS;
      conversa.lembrar();
      expect(enviar).toHaveBeenCalledTimes(1);
    });

    it('não volta a contar o passo que continua na tela enquanto o texto chega', () => {
      const frase = 'Lendo os funis…';
      andar({ frase, texto: '' });
      andar({ frase, texto: TEXTO });
      andar({ frase, texto: `${TEXTO} abrir` });
      relogio = SILENCIO_COM_PASSO_MS;
      conversa.lembrar();

      expect(ditos()).toHaveLength(2);
      expect(ditos().join(' ')).not.toContain(frase);
    });

    it('fala cada frase quando ela fica pronta, e no fim só o que falta', async () => {
      andar({ texto: TEXTO });
      expect(ditos()).toEqual([
        'O funil Consórcio está criado.',
        'Ele tem quatro etapas.',
      ]);

      resolver.ok(`${TEXTO} abrir agora?`);
      await flushPromises();
      expect(ditos().slice(2)).toEqual(['Quer abrir agora?']);
    });

    it('não manda ler item por item o resto comprido', async () => {
      andar({ texto: TEXTO });
      resolver.ok(`${TEXTO} ver ${'cada etapa, '.repeat(30)}uma a uma?`);
      await flushPromises();
      expect(ditos()[2]).toContain('Não leia item por item');
      expect(ditos()[2]).toContain('uma a uma?');
    });

    it('corrige o que ela ouviu quando o final é outro', async () => {
      andar({ texto: TEXTO });
      resolver.ok('Não consegui criar o funil.');
      await flushPromises();
      expect(ditos()[2]).toBe(
        'Correção do que você já contou: Não consegui criar o funil.'
      );
    });

    it('larga o resto de uma resposta quando ela já pediu outra coisa', () => {
      andar({ texto: TEXTO.slice(0, 35) });
      expect(enviar).toHaveBeenCalledTimes(1);
      conversa.receber(ouviu('Agora mostra as conversas.'));
      conversa.receber(delegou('d2'));
      andar({ texto: TEXTO });
      expect(enviar).toHaveBeenCalledTimes(1);

      andar({ texto: 'São sete conversas abertas. Duas' }, 1);
      expect(ditos()[1]).toBe('São sete conversas abertas.');
    });
  });

  it('mostra falando enquanto o som dele toca, mesmo com trabalho em curso', () => {
    conversa.receber(ouviu('Cria um funil.'));
    conversa.receber(delegou('d1'));
    conversa.somDoGuia(true);
    expect(conversa.estado.fase).toBe(FASES.FALANDO);
    conversa.somDoGuia(false);
    expect(conversa.estado.fase).toBe(FASES.FAZENDO);
  });

  it('atende o que ela escreveu no meio da conversa', async () => {
    const trabalho = conversa.escrever('Muda para Contemplado');
    resolver.ok('Troquei.');
    await trabalho;

    expect(perguntar.mock.lastCall[0]).toBe('Muda para Contemplado');
    expect(enviar.mock.calls[0][0].content).toContain('Troquei.');
  });

  it('o recado comprido vai em partes: o GPT-Live recusa o que passa do limite', () => {
    conversa.contar('palavra '.repeat(300));
    const partes = enviar.mock.calls.map(([evento]) => evento.content);
    expect(partes.length).toBeGreaterThan(1);
    expect(partes.every(parte => parte.length <= MAX_POR_VEZ)).toBe(true);
  });

  it('não manda nada depois de encerrar', async () => {
    conversa.receber(ouviu('Cria um funil.'));
    const trabalho = conversa.receber(delegou('d1'));
    conversa.encerrar();
    resolver.ok('Pronto.');
    await trabalho;

    expect(enviar).not.toHaveBeenCalled();
  });

  it('parte a resposta longa sem cortar palavra', () => {
    const texto = 'palavra '.repeat(300).trim();
    const pedacos = emPedacos(texto);

    expect(pedacos.every(p => p.length <= MAX_POR_VEZ)).toBe(true);
    expect(pedacos.join(' ')).toBe(texto);
  });
});
