import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { motivoUtilizavel } from 'dashboard/store/modules/autonomiaGuide';

// O mesmo teto do servidor (`Autonomia::Guide::Arquivos::MAX_BYTES`): o arquivo
// grande demais é recusado antes de gastar a internet da pessoa.
const MAX_BYTES = 25 * 1024 * 1024;
const RECUSAS = [413, 422];
const MAX_NOME = 30;
const ESPERA_ANTES_DE_REPETIR_MS = 2000;

const nomeCurto = ({ name }) =>
  name.length > MAX_NOME ? `${name.slice(0, MAX_NOME - 1)}…` : name;

const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });

// Espera a condição valer. O ouvinte sai sozinho quando ela vale.
export const quando = condicao =>
  new Promise(resolve => {
    const parar = watch(
      condicao,
      vale => {
        if (!vale) return;
        resolve();
        // Já valendo, o `watch` chama antes de devolver o `parar`.
        Promise.resolve().then(() => parar());
      },
      { immediate: true }
    );
  });

// #4083 — a subida dos anexos, no Guia e no Copiloto da equipe. A pessoa nunca
// espera por ela: envia quando quiser, e a mensagem sai quando o arquivo termina.
//
// Falhou no caminho: tenta mais uma vez sozinha, e só então a pessoa vê o "Tentar
// de novo". Recusado (tipo ou tamanho) não adianta repetir: o arquivo sai e o
// `recado` diz o que fazer.
export function useSubidaDeAnexos({ store, vagas, avisarLimite }) {
  const { t } = useI18n();
  // Os motivos desde o último recado lido; com mais de um, um recado só.
  const recusas = ref([]);
  const recado = computed(() =>
    recusas.value.length > 1
      ? t('AUTONOMIA_GUIDE.FILE.REFUSED_MANY', { n: recusas.value.length })
      : recusas.value[0] || ''
  );

  // A conta do envio é a da URL aberta: se a pessoa trocou de conta, o arquivo não
  // vai de novo, para não cair na outra.
  const mandar = async (arquivo, tentativas = 2) => {
    const conta = AutonomiaGuideAPI.accountIdFromRoute;
    try {
      const { data } = await AutonomiaGuideAPI.enviarArquivo(arquivo);
      return { signedId: data.signed_id };
    } catch (error) {
      const { status, data } = error?.response || {};
      if (RECUSAS.includes(status)) {
        const generico = status === 413 ? 'TOO_LARGE' : 'REFUSED';
        return {
          recusa:
            motivoUtilizavel(data?.error) ||
            t(`AUTONOMIA_GUIDE.FILE.${generico}`, {
              nome: nomeCurto(arquivo),
            }),
        };
      }
      if (tentativas <= 1) return { falhou: true };
      await esperar(ESPERA_ANTES_DE_REPETIR_MS);
      if (AutonomiaGuideAPI.accountIdFromRoute !== conta)
        return { falhou: true };
      return mandar(arquivo, tentativas - 1);
    }
  };

  const achar = id => store.arquivos.find(item => item.id === id);

  const subir = id => {
    store.marcarArquivo(id, 'subindo');
    const subida = mandar(achar(id).arquivo).then(resultado => {
      const item = achar(id);
      if (!item) return resultado;
      if (resultado.signedId) {
        store.marcarArquivo(id, 'pronto', resultado.signedId);
      } else if (resultado.falhou) {
        store.marcarArquivo(id, 'erro');
      } else if (!item.turno) {
        // Já enviado, quem resolve é a mensagem dele (`prontosPara`).
        store.removeArquivo(id);
        recusas.value.push(resultado.recusa);
      }
      return resultado;
    });
    store.guardarSubida(id, subida);
    return subida;
  };

  const anexar = async arquivo => {
    if (vagas.value <= 0) {
      avisarLimite();
      return;
    }
    if (arquivo.size > MAX_BYTES) {
      recusas.value.push(
        t('AUTONOMIA_GUIDE.FILE.TOO_LARGE', { nome: nomeCurto(arquivo) })
      );
      return;
    }
    const ehFoto = (arquivo.type || '').startsWith('image/');
    const id = store.addArquivo(arquivo.name, {
      tipo: ehFoto ? 'imagem' : 'documento',
      previa: ehFoto ? URL.createObjectURL(arquivo) : null,
      arquivo,
    });
    await subir(id);
  };

  const tentarDeNovo = id => {
    if (achar(id)?.estado === 'erro') subir(id);
  };

  // Os anexos desta mensagem, já no servidor. O que tinha falhado sobe outra vez.
  // Guarda as subidas na hora: a conversa pode sair da tela antes do fim.
  // -> { signedIds, falhou, recusados: [{ id, recusa }] }
  const prontosPara = async mensagemId => {
    const subidas = store.arquivosDaMensagem(mensagemId).map(item => {
      if (item.estado === 'pronto') return { signedId: item.signedId };
      const subida = item.estado === 'erro' ? subir(item.id) : item.subida;
      return subida.then(resultado => ({ ...resultado, id: item.id }));
    });
    const resultados = await Promise.all(subidas);
    return {
      signedIds: resultados.map(({ signedId }) => signedId),
      falhou: resultados.some(({ falhou }) => falhou),
      recusados: resultados.filter(({ recusa }) => recusa),
    };
  };

  // Um arquivo recusado depois do envio: a mensagem volta para o campo sem ele,
  // com o motivo, para a pessoa escolher outro. Sem isso o pedido sairia pela
  // metade. -> o texto dela.
  const devolver = (mensagemId, recusados) => {
    const texto = store.devolverAoCampo(mensagemId);
    recusados.forEach(({ id }) => store.removeArquivo(id));
    recusas.value.push(...recusados.map(({ recusa }) => recusa));
    return texto;
  };

  const esquecerRecado = () => {
    recusas.value = [];
  };

  return {
    recado,
    esquecerRecado,
    anexar,
    tentarDeNovo,
    prontosPara,
    devolver,
  };
}
