// As pessoas do grupo da conversa aberta e quem já foi marcado na resposta (#3329).
// `null` fora de grupo em caixa WAHA comum com a flag `whatsapp_rich_native`: sem a flag o código da pessoa não vai ao
// conector. `whatsapp_api_group` também é verdadeiro na caixa híbrida, que envia por outro caminho.
import { computed, reactive } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import PessoasDoGrupoAPI from 'dashboard/api/pessoasDoGrupo';
import { caixaDoConector } from '../pele';
import { marcacoesDoTexto, prepararPessoas } from './marcacoes';

export const FLAG_DA_MARCACAO = 'whatsapp_rich_native';
const VALIDADE_DA_LISTA_MS = 5 * 60 * 1000;
// A lista sem a agenda do celular, em que faltam nomes. Um pouco de prazo: a agenda que trava não faz esperar a cada @.
const VALIDADE_SEM_AGENDA_MS = 60 * 1000;
const GUARDADAS = LOCAL_STORAGE_KEYS.MARCACOES_DO_GRUPO;

// Um por conversa: trocar de conversa e voltar mantém a lista e, com o rascunho, quem foi marcado.
const grupos = new Map();

const criarGrupo = (chave, conversaId, repetido) => {
  const grupo = reactive({
    pessoas: null,
    carregando: false,
    falhou: false,
    escolhidas: LocalStorage.getFromJsonStore(GUARDADAS, chave) || [],
  });
  let valeAte = 0;

  const carregar = async () => {
    grupo.falhou = false;
    if (grupo.carregando) return;
    if (grupo.pessoas && Date.now() < valeAte) return;
    grupo.carregando = true;
    grupo.pessoas = null;
    try {
      const { data } = await PessoasDoGrupoAPI.daConversa(conversaId);
      grupo.pessoas = prepararPessoas(data.payload, repetido);
      valeAte =
        Date.now() +
        (data.complete && data.payload.length
          ? VALIDADE_DA_LISTA_MS
          : VALIDADE_SEM_AGENDA_MS);
    } catch {
      // Motor fora do ar ou lento: a tela avisa que a mensagem vai sem marcar.
      grupo.falhou = true;
    } finally {
      grupo.carregando = false;
    }
  };

  const escolher = ({ id, rotulo }) => {
    grupo.escolhidas = [
      ...grupo.escolhidas.filter(outra => outra.rotulo !== rotulo),
      { id, rotulo },
    ];
    LocalStorage.updateJsonStore(GUARDADAS, chave, grupo.escolhidas);
  };

  const limpar = () => {
    grupo.falhou = false;
    grupo.escolhidas = [];
    LocalStorage.deleteFromJsonStore(GUARDADAS, chave);
  };

  return Object.assign(grupo, {
    carregar,
    escolher,
    limpar,
    // A lista não abriu e ainda há um @ no texto: a mensagem vai sem marcar.
    avisar: texto => grupo.falhou && (texto || '').includes('@'),
    rotulos: () => grupo.escolhidas.map(({ rotulo }) => rotulo),
    marcacoes: texto => marcacoesDoTexto(texto || '', grupo.escolhidas),
  });
};

export const useMarcarNoGrupo = () => {
  const { t } = useI18n();
  const conta = useMapGetter('getCurrentAccountId');
  const conversa = useMapGetter('getSelectedChat');
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const flagNaConta = useMapGetter('accounts/isFeatureEnabledonAccount');

  return computed(() => {
    const {
      id,
      inbox_id: caixa,
      whatsapp_api_group: emGrupo,
    } = conversa.value || {};
    const liga =
      emGrupo &&
      caixaDoConector(caixaPorId.value(caixa)) &&
      flagNaConta.value(conta.value, FLAG_DA_MARCACAO);
    if (!liga) return null;

    const chave = `${conta.value}-${id}`;
    if (!grupos.has(chave)) {
      const repetido = dados =>
        t('CONVERSA_CANAL.MARCAR_NO_GRUPO.REPETIDO', dados);
      grupos.set(chave, criarGrupo(chave, id, repetido));
    }
    return grupos.get(chave);
  });
};
