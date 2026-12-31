graph layers {
    api
        | core.keep
        | core.spec
        | drivers.base
        | drivers.container
        | drivers.engine
        | drivers.fake
        | drivers.pick
        | gate;
}

graph spaces {
    space sandjac: native {
        api
            | core.keep
            | core.spec
            | drivers.base
            | drivers.container
            | drivers.engine
            | drivers.fake
            | drivers.pick;
    }

    space gate: native { entry gate; }

    app sandjac { run sandjac; }
    app gate { run gate; }
}

graph import {
    include core.spec ++> drivers.fake | core.keep { Limits, SandboxFile }
    core.spec ++> drivers.base { Spec }
    core.spec ++> drivers.fake { Spec }
    core.spec ++> core.keep {
        Spec,
        spec_problem,
        spec_digest,
        NAME_RULE,
        LONGEST_SECONDS,
        is_name,
        copied,
    }
    core.spec ++> api { Spec }
    include core.spec ++> drivers.container { Limits }
    core.spec ++> drivers.container { Spec, SandboxFile }
    drivers.engine ++> drivers.container { Reply, engine, engine_json }
    drivers.base ++> drivers.container { Driver, Features, Started, Seen }
    drivers.container ++> drivers.pick { Container }
    drivers.base ++> drivers.fake { Driver, Features, Started, Seen }
    drivers.base ++> drivers.pick { Driver }
    drivers.base ++> core.keep { Features, Seen }
    drivers.fake ++> drivers.pick { Fake }
    drivers.pick ++> core.keep { driver }
    core.keep ++> api { Answer, refused, create, read, listed, extend, stop, host_view }
}
