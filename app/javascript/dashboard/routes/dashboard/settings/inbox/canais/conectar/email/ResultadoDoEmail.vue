<script setup>
// #3793 PR 5 — o que a descoberta respondeu, embaixo do e-mail, com o único passo que falta: no Google e na Microsoft,
// entrar (ou, na primeira vez, criar a chave da empresa); nos outros provedores, a senha. O que não dá para conectar
// por aqui (Outlook pessoal, endereço que só repassa, domínio sem e-mail) diz o caminho. Toda resposta deixa a pessoa
// corrigir onde o e-mail fica, se a descoberta errou. A chave salva e nunca usada pede uma conferida antes de entrar, e
// quem mexe nas integrações pode trocar a chave por aqui.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import EmailDescobertaAPI from 'dashboard/api/channel/emailDescoberta';
import Input from 'dashboard/components-next/input/Input.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import BotaoDeEntrar from './BotaoDeEntrar.vue';
import ConectarComSenha from './ConectarComSenha.vue';
import PedidoPronto from './PedidoPronto.vue';
import { useContextoDoEmail } from './contexto';
import {
  chaveAConferir,
  chaveSemUso,
  dataDaChave,
  pareceEmail,
  resultadoDaDescoberta,
  sugestaoComBr,
} from './emailDaJornada';

const emit = defineEmits(['descobrir']);
const { t, locale } = useI18n();
const ctx = useContextoDoEmail();

const resultado = computed(() => resultadoDaDescoberta(ctx.descoberta.value));
const doProvedor = computed(() =>
  ['google', 'microsoft'].includes(resultado.value)
);
const microsoft = computed(() => resultado.value === 'microsoft');
const comSenha = computed(() =>
  ['senha', 'senha_de_app', 'desconhecido', 'indisponivel'].includes(
    resultado.value
  )
);
const chave = computed(() => ctx.chave.value);
// Sem saber se a chave existe (sem permissão, ou a consulta falhou), "Entrar" tenta: sem a chave, a tela diz o que fazer.
const podeEntrar = computed(
  () =>
    chave.value.configurada ||
    ['sem_permissao', 'falhou'].includes(chave.value.estado)
);
// Salva e nunca usada: antes de entrar, a conferida (#3793).
const aConferir = computed(() => chaveAConferir(chave.value));
// Quem não lê as integrações e a conta tem uma chave nunca usada: o pedido para quem administra conferir.
const pedirConferida = computed(
  () =>
    chave.value.estado === 'sem_permissao' &&
    chaveSemUso(chave.value, ctx.descoberta.value)
);
const pedidoDaConferida = computed(() =>
  t('CONECTAR_EMAIL.CONFERIR.PEDIDO', {
    email: ctx.email.value,
    marca: ctx.marca.value,
    doProvedor: microsoft.value
      ? t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DA_MICROSOFT')
      : t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DO_GOOGLE'),
  })
);
const quandoFoiSalva = computed(() => {
  const data = dataDaChave(chave.value.salvaEm, locale.value);
  return data
    ? t('CONECTAR_EMAIL.CONFERIR.SALVA_EM', { data })
    : t('CONECTAR_EMAIL.CONFERIR.SALVA');
});
// Se o provedor barrar, a volta do login mostra o conserto; no Google, para quem não lê a chave, o pedido pronto.
const seBarrar = computed(() => {
  if (microsoft.value) return t('CONECTAR_EMAIL.CONFERIR.SE_BARRAR_MICROSOFT');
  return pedirConferida.value
    ? t('CONECTAR_EMAIL.CONFERIR.SE_BARRAR_PEDIDO_GOOGLE', {
        quem: ctx.quemAdministra.value,
      })
    : t('CONECTAR_EMAIL.CONFERIR.SE_BARRAR_GOOGLE');
});
// Trocar a chave: só quem leu a chave (integration_manage) vê o caminho.
const podeTrocar = computed(
  () => chave.value.estado === 'pronta' && chave.value.configurada
);
const promessas = ['RECEBE', 'RESPONDE'];

// O endereço que só repassa: a pessoa diz para onde, e a descoberta recomeça com ele.
const destino = ref('');
const destinoInvalido = ref(false);
const seguirORepasse = () => {
  const texto = destino.value.trim();
  destinoInvalido.value = !pareceEmail(texto);
  if (!destinoInvalido.value) emit('descobrir', texto);
};

// O domínio sem e-mail terminado em .com: se o .com.br tem e-mail, a tela sugere.
const sugestao = ref('');
watch(
  resultado,
  async atual => {
    sugestao.value = '';
    if (atual !== 'sem_email') return;
    const candidato = sugestaoComBr(ctx.email.value);
    if (!candidato) return;
    try {
      const { data } = await EmailDescobertaAPI.descobrir(candidato);
      if (!['sem_email', 'email_invalido'].includes(data?.situacao))
        sugestao.value = candidato;
    } catch {
      // sem sugestão: o texto pede para conferir o endereço
    }
  },
  { immediate: true }
);
const dominio = computed(() => ctx.email.value.split('@').pop());
const dominioSugerido = computed(() => sugestao.value.split('@').pop());

const ICONE = { google: 'i-woot-gmail', microsoft: 'i-woot-outlook' };
</script>

<template>
  <div
    data-resultado-do-email
    :data-resultado="resultado"
    class="flex flex-col gap-5"
  >
    <div class="h-px bg-n-weak" aria-hidden="true" />

    <template v-if="doProvedor">
      <div class="flex items-center gap-4">
        <span
          class="grid shrink-0 place-items-center size-12 rounded-2xl bg-n-alpha-2"
          aria-hidden="true"
        >
          <span class="size-6 text-n-slate-12" :class="ICONE[resultado]" />
        </span>
        <div class="flex flex-col min-w-0">
          <p class="m-0 text-lg font-semibold text-n-slate-12">
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.MICROSOFT.PROVEDOR')
                : $t('CONECTAR_EMAIL.GOOGLE.PROVEDOR')
            }}
          </p>
          <p class="m-0 text-base text-n-slate-11">
            <template v-if="microsoft">
              {{ $t('CONECTAR_EMAIL.MICROSOFT.EMPRESA') }}
            </template>
            <template v-else-if="ctx.gmailPessoal.value">
              {{ $t('CONECTAR_EMAIL.GOOGLE.PESSOAL') }}
            </template>
            <template v-else>
              {{ $t('CONECTAR_EMAIL.GOOGLE.EMPRESA') }}
            </template>
          </p>
        </div>
      </div>

      <AvisoDaJornada
        v-if="chave.estado === 'buscando' || chave.estado === 'parada'"
        tom="azul"
        girando
        :titulo="$t('CONECTAR_EMAIL.CARREGANDO')"
      />

      <template v-else-if="aConferir || pedirConferida">
        <div
          :data-chave-a-conferir="aConferir || null"
          :data-pedir-conferida="pedirConferida || null"
          class="flex flex-col gap-1"
        >
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.CONFERIR.TITULO_MICROSOFT')
                : $t('CONECTAR_EMAIL.CONFERIR.TITULO_GOOGLE')
            }}
          </p>
          <p v-if="aConferir" class="m-0 text-base text-n-slate-11">
            {{ quandoFoiSalva }}
          </p>
        </div>
        <BotaoDeEntrar :rotulo="$t('CONECTAR_EMAIL.CONFERIR.TENTAR')" />
        <p
          class="flex items-start gap-2 m-0 text-base leading-relaxed text-n-slate-11"
        >
          <span
            class="i-lucide-shield-check size-4 shrink-0 mt-1"
            aria-hidden="true"
          />
          {{ seBarrar }}
        </p>
        <div v-if="aConferir">
          <button
            type="button"
            data-conferir-chave
            class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="ctx.ir(microsoft ? 'mc' : 'gc')"
          >
            {{ $t('CONECTAR_EMAIL.CONFERIR.OUTRAS') }}
          </button>
        </div>
        <details
          v-else
          data-pedir-antes
          class="group rounded-2xl ring-1 ring-inset ring-n-weak"
        >
          <summary
            class="flex items-center justify-between gap-3 px-4 text-base font-semibold list-none cursor-pointer min-h-12 rounded-2xl text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
          >
            {{
              $t('CONECTAR_EMAIL.CONFERIR.PEDIR_ANTES', {
                quem: ctx.quemAdministra.value,
              })
            }}
            <span
              class="i-lucide-chevron-down size-5 shrink-0 transition group-open:rotate-180"
              aria-hidden="true"
            />
          </summary>
          <div class="px-4 pt-2 pb-4">
            <PedidoPronto :texto="pedidoDaConferida" />
          </div>
        </details>
      </template>

      <template v-else-if="podeEntrar">
        <BotaoDeEntrar />
        <template v-if="ctx.problema.value !== 'sem_chave'">
          <p
            class="flex items-start gap-2 m-0 text-base leading-relaxed text-n-slate-11"
          >
            <span
              class="i-lucide-lock size-4 shrink-0 mt-1"
              aria-hidden="true"
            />
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.MICROSOFT.CALMO')
                : $t('CONECTAR_EMAIL.GOOGLE.CALMO')
            }}
          </p>
          <ul class="flex flex-col gap-2 p-0 m-0 list-none" data-promessas>
            <li
              v-for="promessa in promessas"
              :key="promessa"
              class="flex items-start gap-2 text-base text-n-slate-12"
            >
              <span
                class="i-lucide-check size-5 shrink-0 text-n-teal-10"
                aria-hidden="true"
              />
              <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
              {{ $t(`CONECTAR_EMAIL.PROMESSA.${promessa}`) }}
            </li>
          </ul>
        </template>
        <p
          v-if="podeTrocar"
          data-trocar-chave
          class="flex flex-wrap items-center m-0 text-sm gap-x-1 text-n-slate-11"
        >
          {{ $t('CONECTAR_EMAIL.CONFERIR.TROCAR_PERGUNTA') }}
          <button
            type="button"
            class="px-1 text-sm underline rounded-lg min-h-11 text-n-slate-11 underline-offset-4 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="ctx.ir(microsoft ? 'm0' : 'g0')"
          >
            {{ $t('CONECTAR_EMAIL.CONFERIR.TROCAR') }}
          </button>
        </p>
      </template>

      <template v-else>
        <div class="flex flex-col gap-1">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            <template v-if="microsoft">
              {{ $t('CONECTAR_EMAIL.MICROSOFT.PRIMEIRO') }}
            </template>
            <template v-else-if="ctx.gmailPessoal.value">
              {{ $t('CONECTAR_EMAIL.GOOGLE.PRIMEIRO_PESSOAL') }}
            </template>
            <template v-else>
              {{ $t('CONECTAR_EMAIL.GOOGLE.PRIMEIRO') }}
            </template>
          </p>
          <p class="m-0 text-base text-n-slate-11">
            {{
              $t('CONECTAR_EMAIL.APOIO_SEM_CHAVE', { marca: ctx.marca.value })
            }}
          </p>
        </div>
        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-criar-chave
            seta
            icone="i-lucide-key-round"
            :rotulo="
              microsoft
                ? $t('CONECTAR_EMAIL.MICROSOFT.CRIAR')
                : $t('CONECTAR_EMAIL.GOOGLE.CRIAR')
            "
            @click="ctx.ir(microsoft ? 'm0' : 'g0')"
          />
        </div>
        <p
          class="flex items-start gap-2 m-0 text-base leading-relaxed text-n-slate-11"
        >
          <span class="i-lucide-lock size-4 shrink-0 mt-1" aria-hidden="true" />
          <template v-if="microsoft">
            {{ $t('CONECTAR_EMAIL.MICROSOFT.CALMO_CHAVE') }}
          </template>
          <template v-else-if="ctx.gmailPessoal.value">
            {{ $t('CONECTAR_EMAIL.GOOGLE.CALMO_CHAVE_PESSOAL') }}
          </template>
          <template v-else>
            {{ $t('CONECTAR_EMAIL.GOOGLE.CALMO_CHAVE') }}
          </template>
        </p>
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          <span class="inline-flex items-center gap-2">
            <span
              class="i-lucide-sparkles size-4 shrink-0"
              aria-hidden="true"
            />
            {{ $t('CONECTAR_EMAIL.GUIA.COM_IA') }}
          </span>
          <button
            type="button"
            data-com-ia
            class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="ctx.ir('x0')"
          >
            {{ $t('CONECTAR_EMAIL.GUIA.COM_IA_LINK') }}
          </button>
        </p>
      </template>
    </template>

    <AvisoDaJornada
      v-else-if="resultado === 'outlook_pessoal'"
      data-outlook-pessoal
      :titulo="$t('CONECTAR_EMAIL.OUTLOOK_PESSOAL.PROVEDOR')"
      :texto="$t('CONECTAR_EMAIL.OUTLOOK_PESSOAL.TEXTO')"
    >
      <p class="m-0 text-base leading-relaxed text-n-slate-12">
        {{ $t('CONECTAR_EMAIL.OUTLOOK_PESSOAL.AINDA_NAO') }}
      </p>
      <p data-prazo-da-equipe class="m-0 text-base text-n-slate-12">
        {{ $t('CONECTAR_EMAIL.PRAZO_DA_EQUIPE') }}
      </p>
      <template #acoes>
        <AjudaDoEmail
          principal
          motivo="OUTLOOK_PESSOAL"
          :email="ctx.email.value"
          :rotulo="$t('CONECTAR_EMAIL.OUTLOOK_PESSOAL.BOTAO')"
        />
      </template>
    </AvisoDaJornada>

    <template v-else-if="resultado === 'repassa'">
      <AvisoDaJornada
        data-repassa
        tom="azul"
        icone="i-lucide-forward"
        :titulo="$t('CONECTAR_EMAIL.REPASSA.PROVEDOR')"
        :texto="$t('CONECTAR_EMAIL.REPASSA.TEXTO')"
      >
        <p class="m-0 text-base leading-relaxed text-n-slate-12">
          {{ $t('CONECTAR_EMAIL.REPASSA.RESPOSTAS') }}
        </p>
      </AvisoDaJornada>
      <form
        novalidate
        class="flex flex-col gap-3 sm:flex-row sm:items-start"
        @submit.prevent="seguirORepasse"
      >
        <Input
          v-model="destino"
          data-campo="destino"
          type="email"
          class="[&>p]:!text-sm flex-1"
          custom-input-class="!h-12 !text-base"
          wrap-message
          :label="$t('CONECTAR_EMAIL.REPASSA.CAMPO')"
          :message="
            destinoInvalido
              ? $t('CONECTAR_EMAIL.PERGUNTA.INVALIDO')
              : $t('CONECTAR_EMAIL.REPASSA.DICA', { email: ctx.email.value })
          "
          :message-type="destinoInvalido ? 'error' : 'info'"
        />
        <BotaoDaJornada
          data-seguir-repasse
          tipo="submit"
          seta
          class="sm:mt-7"
          :rotulo="$t('CONECTAR_EMAIL.REPASSA.CONTINUAR')"
        />
      </form>
      <AjudaDoEmail
        discreto
        motivo="PASSO"
        :email="ctx.email.value"
        :rotulo="$t('CONECTAR_EMAIL.REPASSA.NAO_SEI')"
      />
    </template>

    <AvisoDaJornada
      v-else-if="resultado === 'sem_email'"
      data-sem-email
      tom="rubi"
      alerta
      :titulo="$t('CONECTAR_EMAIL.SEM_EMAIL.TITULO')"
      :texto="
        sugestao
          ? $t('CONECTAR_EMAIL.SEM_EMAIL.TEXTO_SUGESTAO', {
              dominio,
              sugestao: dominioSugerido,
            })
          : $t('CONECTAR_EMAIL.SEM_EMAIL.TEXTO', { dominio })
      "
    >
      <template v-if="sugestao" #acoes>
        <BotaoDaJornada
          data-usar-sugestao
          :rotulo="$t('CONECTAR_EMAIL.SEM_EMAIL.USAR', { email: sugestao })"
          @click="emit('descobrir', sugestao)"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="resultado === 'invalido'"
      data-invalido
      tom="rubi"
      alerta
      :titulo="$t('CONECTAR_EMAIL.PERGUNTA.INVALIDO')"
    />

    <ConectarComSenha v-else-if="comSenha" :key="ctx.email.value" />

    <p
      v-if="doProvedor || comSenha"
      data-nao-e-esse
      class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
    >
      {{ $t('CONECTAR_EMAIL.PERGUNTA.NAO_E_ESSE') }}
      <button
        type="button"
        data-escolher-onde
        class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ctx.ir('onde')"
      >
        {{ $t('CONECTAR_EMAIL.PERGUNTA.ESCOLHER') }}
      </button>
    </p>
    <div v-else-if="resultado === 'outlook_pessoal'">
      <button
        type="button"
        data-outro-email
        class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ctx.outroEmail()"
      >
        {{ $t('CONECTAR_EMAIL.EM_OUTRA_CONTA.OUTRO_EMAIL') }}
      </button>
    </div>
  </div>
</template>
