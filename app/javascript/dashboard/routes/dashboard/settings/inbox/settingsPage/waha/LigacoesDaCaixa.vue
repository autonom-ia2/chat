<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
// #3509: o limite opcional de ligações feitas por dia, desligado por padrão (nulo no servidor = sem limite).
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useRoute, useRouter } from 'vue-router';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixaVisual from './LigacoesDaCaixaVisual.vue';
import LigacoesDaCaixaCartao from './LigacoesDaCaixaCartao.vue';
import MusicaDaCaixa from './MusicaDaCaixa.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
  // #3669: o desenho da tela nova do canal (LigacoesDaCaixaCartao).
  telaNova: { type: Boolean, default: false },
});

// #3748: o bloco "Atender ligações" do WhatsApp oficial com o celular conectado. Sem as ligações na conta, o servidor
// responde 404 e o bloco não aparece.
const emit = defineEmits(['semLigacoes', 'religarCelular']);
const hibrido = computed(() => Boolean(props.inbox.whatsapp_hibrido));
const semLigacoes = ref(false);
// #3748 (D3): o número já atende ligações por outro canal.
const outraCaixa = ref(null);
const podeTrocar = ref(false);

const ligado = ref(false);
const situacao = ref('desligado');
const disponivel = ref(true);
const motivo = ref('');
const podeMudar = ref(false);
// Até ler a chave, nada de mostrar "Desligado" nem deixar tocar na chave.
const lida = ref(false);
// O que a pessoa pediu por último, para o "Tentar de novo".
const pedido = ref(true);
const LIMITE_PADRAO = 20;
const liga = ref(false);
const limitePorDia = ref(null);
const feitasHoje = ref(0);
const limiteSalvo = ref(false);
const limiteNaoSalvo = ref(false);
// O limite que o servidor tem gravado, para voltar a ele se a gravação não passar.
let limiteNoServidor = null;

// A caixa já recebia ligações quando a tela abriu (null até a primeira leitura).
let chegouLigada = null;
const mostrar = data => {
  if (chegouLigada === null) chegouLigada = data.ligada === true;
  lida.value = true;
  ligado.value = data.ligada;
  disponivel.value = data.disponivel;
  motivo.value = data.motivo || '';
  podeMudar.value = data.pode_mudar;
  situacao.value = data.ligada ? 'ligado' : 'desligado';
  liga.value = data.liga === true;
  limitePorDia.value = data.limite_por_dia ?? null;
  feitasHoje.value = data.feitas_hoje ?? 0;
  limiteNoServidor = limitePorDia.value;
};

// O número muda na tela na hora; o servidor recebe só o último, um pouco depois de a pessoa parar de tocar no + e no
// −, e um pedido por vez (o que chegar por último no servidor é sempre o último que a pessoa escolheu). O "Salvo."
// aparece depois de gravar; se não gravar, o número volta ao que o servidor tem e a tela diz como tentar de novo.
const ESPERA_PARA_SALVAR_MS = 600;
let relogioDoLimite = null;
let salvando = false;
// undefined = nada esperando para ir ao servidor (null é "sem limite").
let limiteAEnviar;
let limiteQueNaoPassou = null;

const enviarLimite = async () => {
  if (salvando || limiteAEnviar === undefined) return;
  const valor = limiteAEnviar;
  limiteAEnviar = undefined;
  salvando = true;
  try {
    const { data } = await LigacoesWahaAPI.mudarLimite(props.inbox.id, valor);
    if (limiteAEnviar === undefined) {
      mostrar(data);
      limiteSalvo.value = true;
    } else limiteNoServidor = data.limite_por_dia ?? null;
  } catch (_) {
    if (limiteAEnviar === undefined) {
      limiteQueNaoPassou = valor;
      limitePorDia.value = limiteNoServidor;
      limiteNaoSalvo.value = true;
    }
  } finally {
    salvando = false;
    enviarLimite();
  }
};

const salvarLimite = valor => {
  limiteSalvo.value = false;
  limiteNaoSalvo.value = false;
  limitePorDia.value = valor;
  limiteAEnviar = valor;
  clearTimeout(relogioDoLimite);
  relogioDoLimite = setTimeout(enviarLimite, ESPERA_PARA_SALVAR_MS);
};

// Saiu da aba antes de o relógio vencer: o último número escolhido ainda vai.
onBeforeUnmount(() => {
  clearTimeout(relogioDoLimite);
  enviarLimite();
});

const ler = async () => {
  try {
    const { data } = await LigacoesWahaAPI.chave(props.inbox.id);
    mostrar(data);
  } catch (erro) {
    lida.value = true;
    const status = erro?.response?.status;
    // #3763: 401 é quem vê a caixa pelas configurações sem ser membro (o Pundit responde 401): as ligações não são
    // dela, e o bloco some em vez de um "Tentar de novo" que nunca abre. Só o 404 (a conta sem ligações) avisa a
    // parte: as ligações existem, e o aviso de desconectar continua dizendo que elas param junto.
    if (hibrido.value && [401, 403, 404].includes(status)) {
      semLigacoes.value = true;
      if (status === 404) emit('semLigacoes');
      return;
    }
    situacao.value = 'erro_leitura';
  }
};

// #3530 — quem veio da linha "Ligações" de um agente (`?voltar=`, com o `nome` dele) lê de onde veio, tem sempre como
// voltar (também quando a caixa ainda não pode ligar) e volta sozinho para lá assim que a caixa passa a receber
// ligações, com o próximo passo. Só caminho do próprio painel, na mesma conta. Quem chegou com a caixa já ligada
// (veio ajustar o limite, por exemplo) fica na tela.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const caminhoDeVolta = computed(() => {
  const { voltar } = route.query;
  const daConta = `/app/accounts/${route.params.accountId}/`;
  return typeof voltar === 'string' && voltar.startsWith(daConta) ? voltar : '';
});
const nomeDoAgente = computed(() =>
  typeof route.query.nome === 'string' ? route.query.nome : ''
);
const voltarSeVeioDeFora = () => {
  if (!caminhoDeVolta.value) return;
  if (nomeDoAgente.value) {
    // Quem veio de um agente que já atendia (a regra ligada, `ja_atende`) só precisa saber que as ligações voltaram.
    useAlert(
      route.query.ja_atende === '1'
        ? t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.PRONTO_DE_NOVO')
        : t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.PRONTO', {
            nome: nomeDoAgente.value,
          })
    );
  }
  router.push(caminhoDeVolta.value);
};

const mudar = async (ligar, { trocar = false } = {}) => {
  pedido.value = ligar;
  situacao.value = ligar ? 'ligando' : 'desligando';
  if (trocar) situacao.value = 'trocando';
  try {
    const { data } = await LigacoesWahaAPI.mudarChave(props.inbox.id, ligar, {
      trocar,
    });
    outraCaixa.value = null;
    mostrar(data);
    if (data.ligada && !chegouLigada) voltarSeVeioDeFora();
  } catch (erro) {
    const resposta = erro?.response?.data;
    // #3748: o servidor diz que nada mudou (outra pessoa mexeu ao mesmo tempo): mostra o que vale agora e oferece tentar de novo.
    if (resposta?.error === 'not_changed') {
      await ler();
      situacao.value = 'erro';
      return;
    }
    if (resposta?.error === 'numero_ja_atendido' && resposta.caixa) {
      outraCaixa.value = resposta.caixa;
      podeTrocar.value = resposta.pode_trocar === true;
      situacao.value = ligado.value ? 'ligado' : 'desligado';
      return;
    }
    situacao.value = 'erro';
  }
};
const trocar = () => mudar(true, { trocar: true });

const tentarDeNovo = () => {
  if (situacao.value === 'erro_leitura') {
    lida.value = false;
    ler();
    return;
  }
  mudar(pedido.value);
};

onMounted(ler);
</script>

<template>
  <div>
    <div
      v-if="caminhoDeVolta && nomeDoAgente && !semLigacoes"
      class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2 mb-4 rounded-xl bg-n-teal-2 outline outline-1 outline-n-teal-5"
      data-veio-do-agente
    >
      <span
        class="i-lucide-corner-up-left size-5 shrink-0 text-n-teal-11"
        aria-hidden="true"
      />
      <p class="flex-1 min-w-[220px] m-0 py-2 text-sm text-n-slate-12">
        {{
          disponivel
            ? t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.VEIO', {
                nome: nomeDoAgente,
              })
            : t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.VEIO_PENDENTE', {
                nome: nomeDoAgente,
              })
        }}
      </p>
      <Button
        :label="
          t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.VOLTAR', {
            nome: nomeDoAgente,
          })
        "
        variant="link"
        class="!h-11"
        data-voltar-para-o-agente
        @click="router.push(caminhoDeVolta)"
      />
    </div>
    <Spinner v-if="!lida" class="size-6 text-n-slate-11" />
    <div
      v-else-if="!semLigacoes"
      class="flex flex-col"
      :class="telaNova ? 'gap-4' : 'gap-8'"
    >
      <LigacoesDaCaixaCartao
        v-if="telaNova"
        :situacao="situacao"
        :ligado="ligado"
        :disponivel="disponivel"
        :motivo="motivo"
        :pode-mudar="podeMudar"
        :liga="liga"
        :limite-ligado="limitePorDia !== null"
        :limite-por-dia="limitePorDia ?? LIMITE_PADRAO"
        :feitas-hoje="feitasHoje"
        :limite-salvo="limiteSalvo"
        :limite-nao-salvo="limiteNaoSalvo"
        :hibrido="hibrido"
        :outra-caixa="outraCaixa"
        :pode-trocar="podeTrocar"
        :inbox="inbox"
        @alternar="mudar(!ligado)"
        @religar-celular="emit('religarCelular')"
        @trocar="trocar"
        @tentar-de-novo="tentarDeNovo"
        @alternar-limite="
          salvarLimite(limitePorDia === null ? LIMITE_PADRAO : null)
        "
        @mudar-limite="salvarLimite"
        @tentar-salvar-limite="salvarLimite(limiteQueNaoPassou)"
      >
        <template #ajustes>
          <MusicaDaCaixa :inbox="inbox" tela-nova />
        </template>
      </LigacoesDaCaixaCartao>
      <LigacoesDaCaixaVisual
        v-else
        :situacao="situacao"
        :ligado="ligado"
        :disponivel="disponivel"
        :motivo="motivo"
        :pode-mudar="podeMudar"
        :liga="liga"
        :limite-ligado="limitePorDia !== null"
        :limite-por-dia="limitePorDia ?? LIMITE_PADRAO"
        :feitas-hoje="feitasHoje"
        :limite-salvo="limiteSalvo"
        :limite-nao-salvo="limiteNaoSalvo"
        :outra-caixa="outraCaixa"
        :pode-trocar="podeTrocar"
        :hibrido="hibrido"
        :inbox="inbox"
        @alternar="mudar(!ligado)"
        @trocar="trocar"
        @tentar-de-novo="tentarDeNovo"
        @alternar-limite="
          salvarLimite(limitePorDia === null ? LIMITE_PADRAO : null)
        "
        @mudar-limite="salvarLimite"
        @tentar-salvar-limite="salvarLimite(limiteQueNaoPassou)"
      />
      <!-- #3512: a música que o cliente ouve em espera; só com as ligações pelo painel ligadas -->
      <MusicaDaCaixa v-if="ligado && !telaNova" :inbox="inbox" />
    </div>
  </div>
</template>
