<script setup>
// Aba "Ligações" da caixa WAHA (#3502): lê e muda a chave no servidor. O desenho fica no LigacoesDaCaixaVisual.
// Quem só vê a caixa lê a chave sem poder mudar; a caixa que ainda não pode ligar diz por quê e quem resolve.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useRoute, useRouter } from 'vue-router';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import LigacoesDaCaixaVisual from './LigacoesDaCaixaVisual.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const ligado = ref(false);
const situacao = ref('desligado');
const disponivel = ref(true);
const motivo = ref('');
const podeMudar = ref(false);
// Até ler a chave, nada de mostrar "Desligado" nem deixar tocar na chave.
const lida = ref(false);
// O que a pessoa pediu por último, para o "Tentar de novo".
const pedido = ref(true);

const mostrar = data => {
  lida.value = true;
  ligado.value = data.ligada;
  disponivel.value = data.disponivel;
  motivo.value = data.motivo || '';
  podeMudar.value = data.pode_mudar;
  situacao.value = data.ligada ? 'ligado' : 'desligado';
};

const ler = async () => {
  try {
    const { data } = await LigacoesWahaAPI.chave(props.inbox.id);
    mostrar(data);
  } catch (_) {
    lida.value = true;
    situacao.value = 'erro_leitura';
  }
};

// #3530 — quem veio da linha "Ligações" de um agente (`?voltar=`, com o `nome` dele) lê de onde veio, tem sempre como
// voltar (também quando a caixa ainda não pode ligar) e volta sozinho para lá assim que a caixa passa a receber
// ligações, com o próximo passo. Só caminho do próprio painel.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const caminhoDeVolta = computed(() => {
  const { voltar } = route.query;
  return typeof voltar === 'string' && voltar.startsWith('/app/accounts/')
    ? voltar
    : '';
});
const nomeDoAgente = computed(() =>
  typeof route.query.nome === 'string' ? route.query.nome : ''
);
const voltarSeVeioDeFora = () => {
  if (!caminhoDeVolta.value) return;
  if (nomeDoAgente.value) {
    useAlert(
      t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.PRONTO', {
        nome: nomeDoAgente.value,
      })
    );
  }
  router.push(caminhoDeVolta.value);
};

const mudar = async ligar => {
  pedido.value = ligar;
  situacao.value = ligar ? 'ligando' : 'desligando';
  try {
    const { data } = await LigacoesWahaAPI.mudarChave(props.inbox.id, ligar);
    mostrar(data);
    if (data.ligada) voltarSeVeioDeFora();
  } catch (_) {
    situacao.value = 'erro';
  }
};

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
      v-if="caminhoDeVolta && nomeDoAgente"
      class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2 mb-4 rounded-xl bg-n-teal-2 outline outline-1 outline-n-teal-5"
      data-veio-do-agente
    >
      <span
        class="i-lucide-corner-up-left size-5 shrink-0 text-n-teal-11"
        aria-hidden="true"
      />
      <p class="flex-1 min-w-[220px] m-0 py-2 text-sm text-n-slate-12">
        {{
          t('AGENTS.JORNADA.PAGINA.LIGACOES.CAIXA.VEIO', { nome: nomeDoAgente })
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
    <LigacoesDaCaixaVisual
      v-else
      :situacao="situacao"
      :ligado="ligado"
      :disponivel="disponivel"
      :motivo="motivo"
      :pode-mudar="podeMudar"
      @alternar="mudar(!ligado)"
      @tentar-de-novo="tentarDeNovo"
    />
  </div>
</template>
